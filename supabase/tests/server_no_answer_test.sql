-- Sending on unanswered requests from the server (migration 20261125000000).
-- Run with supabase/tests/run.sh.
\set ON_ERROR_STOP on
\set QUIET on
\o /dev/null

insert into auth.users (id, phone, is_anonymous) values
  ('00000000-0000-0000-0000-000000001ca1', '254700001101', false), -- mechanic S1, nearest
  ('00000000-0000-0000-0000-000000001ca2', '254700001102', false), -- mechanic S2
  ('00000000-0000-0000-0000-000000001cd1', null, true),            -- owners, one request each
  ('00000000-0000-0000-0000-000000001cd2', null, true),
  ('00000000-0000-0000-0000-000000001cd3', null, true),
  ('00000000-0000-0000-0000-000000001cd4', null, true),
  ('00000000-0000-0000-0000-000000001cd5', null, true),
  ('00000000-0000-0000-0000-000000001cd6', null, true);

-- Machakos (37.26, -1.52): nobody from the other test files is near.
insert into public.providers (id, owner_user_id, type, display_name, business_phone, area, location, service_radius_km, status) values
  ('ec000000-0000-0000-0000-0000000000a1', '00000000-0000-0000-0000-000000001ca1', 'mobile_mechanic', 'S1', '+254700001101', 'Machakos', 'SRID=4326;POINT(37.2600 -1.5200)', 5, 'approved'),
  ('ec000000-0000-0000-0000-0000000000a2', '00000000-0000-0000-0000-000000001ca2', 'mobile_mechanic', 'S2', '+254700001102', 'Machakos', 'SRID=4326;POINT(37.2700 -1.5200)', 5, 'approved');
insert into public.verification_checks (provider_id, kind, status) values
  ('ec000000-0000-0000-0000-0000000000a1', 'identity', 'passed'),
  ('ec000000-0000-0000-0000-0000000000a2', 'identity', 'passed');
insert into public.availability (provider_id, status, expires_at) values
  ('ec000000-0000-0000-0000-0000000000a1', 'available', now() + interval '1 hour'),
  ('ec000000-0000-0000-0000-0000000000a2', 'available', now() + interval '1 hour');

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
-- An owner sends S1 a request, as the app does.
create function pg_temp.send(owner uuid, id uuid, mode public.request_mode default 'come_to_me')
returns void language plpgsql as $$
begin
  perform pg_temp.as_user(owner);
  set local role authenticated;
  insert into public.service_requests (id, user_id, provider_id, mode, location, area)
  values (id, owner, 'ec000000-0000-0000-0000-0000000000a1', mode,
          'SRID=4326;POINT(37.2600 -1.5200)', 'Machakos');
  reset role;
end $$;
create function pg_temp.wait(id uuid, mins integer) returns void language sql as $$
  update public.service_requests set assigned_at = now() - make_interval(mins => mins) where id = $1;
$$;
create function pg_temp.holder(id uuid) returns uuid language sql as $$
  select provider_id from public.service_requests where service_requests.id = $1;
$$;

begin;
select pg_temp.send('00000000-0000-0000-0000-000000001cd1', 'ec300000-0000-0000-0000-000000000001'); -- 6 min, no answer
select pg_temp.send('00000000-0000-0000-0000-000000001cd2', 'ec300000-0000-0000-0000-000000000002'); -- 3 min
select pg_temp.send('00000000-0000-0000-0000-000000001cd3', 'ec300000-0000-0000-0000-000000000003'); -- already re-sent 3 times
select pg_temp.send('00000000-0000-0000-0000-000000001cd4', 'ec300000-0000-0000-0000-000000000004'); -- taken
select pg_temp.send('00000000-0000-0000-0000-000000001cd5', 'ec300000-0000-0000-0000-000000000005',
                    'visit_garage');                                                               -- no garage near
commit;
select pg_temp.wait('ec300000-0000-0000-0000-000000000001', 6);
select pg_temp.wait('ec300000-0000-0000-0000-000000000002', 3);
select pg_temp.wait('ec300000-0000-0000-0000-000000000003', 6);
update public.service_requests set rematch_count = 3 where id = 'ec300000-0000-0000-0000-000000000003';
select pg_temp.wait('ec300000-0000-0000-0000-000000000005', 6);
select pg_temp.as_user('00000000-0000-0000-0000-000000001ca1');
set role authenticated;
select public.respond_to_request('ec300000-0000-0000-0000-000000000004', true);
reset role;
select pg_temp.wait('ec300000-0000-0000-0000-000000000004', 6);

-- 1. Nobody can run the server step from the app: not an owner, not a mechanic.
select pg_temp.as_user('00000000-0000-0000-0000-000000001cd1');
set role authenticated;
select pg_temp.refused($$ select public.resend_unanswered_requests() $$, 'owner ran the server step');
select pg_temp.refused($$ select public.hand_on_unanswered('ec300000-0000-0000-0000-000000000001') $$,
  'owner ran the shared step directly');
reset role;
select pg_temp.as_user('00000000-0000-0000-0000-000000001ca1');
set role authenticated;
select pg_temp.refused($$ select public.resend_unanswered_requests() $$, 'mechanic ran the server step');
reset role;
set role anon;
select pg_temp.refused($$ select public.resend_unanswered_requests() $$, 'signed-out ran the server step');
reset role;

-- 2. The server's run, with no owner screen open, moves only the one that waited 5 minutes.
select pg_temp.check(public.resend_unanswered_requests() = 1, 'expected exactly one request moved');
select pg_temp.check((select provider_id = 'ec000000-0000-0000-0000-0000000000a2'
                             and handoff = 'no_answer' and rematch_count = 1
                             and assigned_at > now() - interval '1 minute'
                             and responded_at is null
                             and 'ec000000-0000-0000-0000-0000000000a1' = any (declined_provider_ids)
                        from public.service_requests where id = 'ec300000-0000-0000-0000-000000000001'),
  'request 1 not handed to S2 correctly');
-- S2 got the usual text about it.
select pg_temp.check((select count(*) = 1 from public.sms_outbox
                       where kind = 'request' and ref_id = 'ec300000-0000-0000-0000-000000000001'
                         and to_phone = '+254700001102'), 'S2 not texted');
-- 3. Left alone: under 5 minutes, 3 re-sends used up, already taken, nobody else fits.
select pg_temp.check(pg_temp.holder('ec300000-0000-0000-0000-000000000002') = 'ec000000-0000-0000-0000-0000000000a1', 'moved before 5 minutes');
select pg_temp.check(pg_temp.holder('ec300000-0000-0000-0000-000000000003') = 'ec000000-0000-0000-0000-0000000000a1', 'moved after 3 re-sends');
select pg_temp.check((select status = 'accepted' and provider_id = 'ec000000-0000-0000-0000-0000000000a1'
                        from public.service_requests where id = 'ec300000-0000-0000-0000-000000000004'), 'taken job moved');
select pg_temp.check((select provider_id = 'ec000000-0000-0000-0000-0000000000a1'
                             and declined_provider_ids = '{}' and rematch_count = 0
                        from public.service_requests where id = 'ec300000-0000-0000-0000-000000000005'),
  'request with nobody else to take it was changed');

-- 4. Running again soon after moves nothing: S2's 5 minutes start now.
select pg_temp.check(public.resend_unanswered_requests() = 0, 'second run moved something');

-- 5. A request older than 24 hours is left alone.
update public.service_requests set created_at = now() - interval '25 hours'
 where id = 'ec300000-0000-0000-0000-000000000001';
select pg_temp.wait('ec300000-0000-0000-0000-000000000001', 10);
select pg_temp.check(public.resend_unanswered_requests() = 0, 'old request moved');

-- 6. The owner's waiting screen still works, and only for their own request.
select pg_temp.send('00000000-0000-0000-0000-000000001cd6', 'ec300000-0000-0000-0000-000000000006');
select pg_temp.wait('ec300000-0000-0000-0000-000000000006', 3);
select pg_temp.as_user('00000000-0000-0000-0000-000000001cd6');
set role authenticated;
select pg_temp.check(not public.nudge_my_request('ec300000-0000-0000-0000-000000000006'), 'owner nudge moved it before 5 minutes');
reset role;
select pg_temp.wait('ec300000-0000-0000-0000-000000000006', 6);
select pg_temp.as_user('00000000-0000-0000-0000-000000001cd1');
set role authenticated;
select pg_temp.refused($$ select public.nudge_my_request('ec300000-0000-0000-0000-000000000006') $$,
  'owner nudged someone else''s request');
reset role;
select pg_temp.as_user('00000000-0000-0000-0000-000000001cd6');
set role authenticated;
select pg_temp.check(public.nudge_my_request('ec300000-0000-0000-0000-000000000006'), 'owner nudge did not move it');
reset role;
select pg_temp.check(pg_temp.holder('ec300000-0000-0000-0000-000000000006') = 'ec000000-0000-0000-0000-0000000000a2', 'owner nudge went to the wrong mechanic');

\o
\echo 'server no-answer re-send: all checks passed'
