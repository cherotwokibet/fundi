-- The audit log and requests per day (migration 20261127000000).
-- Run with supabase/tests/run.sh.
\set ON_ERROR_STOP on
\set QUIET on
\o /dev/null

insert into auth.users (id, phone, is_anonymous) values
  ('00000000-0000-0000-0000-000000001ea1', '254700001301', false), -- mechanic
  ('00000000-0000-0000-0000-000000001ed1', null, true),            -- car owner
  ('00000000-0000-0000-0000-000000001ef1', '254700001309', false); -- admin
insert into public.profiles (id, role) values ('00000000-0000-0000-0000-000000001ef1', 'admin');

create function pg_temp.as_user(p uuid) returns void language sql as $$
  select set_config('test.uid', coalesce(p::text, ''), false);
$$;
create function pg_temp.check(ok boolean, what text) returns void language plpgsql as $$
begin
  if ok is not true then raise exception 'FAIL: %', what; end if;
end $$;
create function pg_temp.refused(stmt text, what text) returns void language plpgsql as $$
begin
  begin
    execute stmt;
  exception when others then
    return;
  end;
  raise exception 'FAIL: %', what;
end $$;
create function pg_temp.logged(p_action text, p_target uuid) returns bigint language sql as $$
  select count(*) from public.admin_audit where action = p_action and target_id = p_target;
$$;

-- The admin adds a mobile mechanic and a garage, ticks the ID check, approves,
-- links the mechanic to the garage, then pauses the mechanic.
select pg_temp.as_user('00000000-0000-0000-0000-000000001ef1');
set role authenticated;
create temp table ids as
select public.admin_create_provider('mobile_mechanic', 'Audit Mobile', '0700001301', 'Thika',
         -1.03, 37.07, '0700001301') as mech,
       public.admin_create_provider('garage', 'Audit Garage', '0700001302', 'Thika',
         -1.03, 37.08, '0700001302') as garage;
select public.admin_set_check((select mech from ids), 'identity', true);
select public.admin_set_status((select mech from ids), 'approved');
select public.admin_link_garage((select mech from ids), (select garage from ids));
-- 1. Pausing needs a reason.
select pg_temp.refused($$ select public.admin_set_status((select mech from ids), 'suspended') $$,
  'paused with no reason');
select pg_temp.refused($$ select public.admin_set_status((select mech from ids), 'suspended', '  ') $$,
  'paused with a blank reason');
select public.admin_set_status((select mech from ids), 'suspended', 'Owner said he did not come');
reset role;

-- 2. Each step is in the log, by whom, from what to what, and why.
select pg_temp.check(pg_temp.logged('listing.added', (select mech from ids)) = 1, 'add not logged');
select pg_temp.check((select count(*) = 1 from public.admin_audit
                       where action = 'check.identity' and target_id = (select mech from ids)
                         and to_value = 'passed' and actor = '00000000-0000-0000-0000-000000001ef1'),
  'ID check not logged with the admin');
select pg_temp.check((select count(*) = 1 from public.admin_audit
                       where action = 'listing.status' and target_id = (select mech from ids)
                         and from_value = 'pending' and to_value = 'approved' and reason is null),
  'approval not logged');
select pg_temp.check((select count(*) = 1 from public.admin_audit
                       where action = 'listing.status' and target_id = (select mech from ids)
                         and to_value = 'suspended' and reason = 'Owner said he did not come'),
  'pause or its reason not logged');
select pg_temp.check((select count(*) = 1 from public.admin_audit
                       where action = 'listing.garage' and to_value = 'Audit Garage'),
  'garage link not logged');
select pg_temp.check((select count(*) = 2 from public.admin_audit where action = 'person.added'
                       and target_id in ((select mech from ids), (select garage from ids))),
  'owners not logged as people added');
-- The reason does not leak into later changes in the same transaction.
select pg_temp.check((select count(*) = 0 from public.admin_audit
                       where action <> 'listing.status' and reason is not null), 'reason leaked');

-- 3. Nobody writes, edits or deletes the log, admins included.
select pg_temp.as_user('00000000-0000-0000-0000-000000001ef1');
set role authenticated;
select pg_temp.refused($$ insert into public.admin_audit (action, target_kind) values ('fake', 'listing') $$,
  'admin wrote the log');
select pg_temp.refused($$ delete from public.admin_audit $$, 'admin deleted the log');
select pg_temp.refused($$ update public.admin_audit set reason = 'changed' $$, 'admin edited the log');
select pg_temp.refused($$ select * from public.admin_audit $$, 'log read directly');
-- 4. Admins read it newest first, by kind or by one listing.
select pg_temp.check((select action = 'listing.status' and to_value = 'suspended' and actor_phone = '254700001309'
                        from public.admin_activity(p_limit => 1)), 'newest first or actor phone wrong');
select pg_temp.check((select count(*) >= 5 and bool_and(target_id = (select mech from ids))
                        from public.admin_activity(p_target => (select mech from ids))), 'per-listing filter');
select pg_temp.check((select bool_and(target_kind = 'person') from public.admin_activity('person')), 'kind filter');
reset role;

-- 5. Others cannot read it.
select pg_temp.as_user('00000000-0000-0000-0000-000000001ed1');
set role authenticated;
select pg_temp.refused($$ select * from public.admin_activity() $$, 'owner read the log');
select pg_temp.refused($$ select * from public.admin_requests_by_day() $$, 'owner read requests per day');
select pg_temp.refused($$ select public.admin_set_status((select mech from ids), 'approved') $$, 'owner approved');
reset role;
set role anon;
select pg_temp.refused($$ select * from public.admin_activity() $$, 'signed-out read the log');
reset role;

-- 6. Requests per day: 14 days by default, today last, days with none as 0.
insert into public.service_requests (user_id, provider_id, mode, location, area, created_at, status, responded_at)
values ('00000000-0000-0000-0000-000000001ed1', null, 'come_to_me', 'SRID=4326;POINT(37.07 -1.03)', 'Thika', now(), 'requested', null);
select pg_temp.as_user('00000000-0000-0000-0000-000000001ef1');
set role authenticated;
select pg_temp.check((select count(*) = 14 from public.admin_requests_by_day()), 'not 14 days');
select pg_temp.check((select day = (now() at time zone 'Africa/Nairobi')::date and sent >= 1
                        from public.admin_requests_by_day() order by day desc limit 1), 'today not last or not counted');
select pg_temp.check((select count(*) = 90 from public.admin_requests_by_day(500)), 'days not capped at 90');
reset role;

\o
\echo 'admin audit log: all checks passed'
