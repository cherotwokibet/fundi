-- Personal demo links (migration 20261209000000).
-- Run with supabase/tests/run.sh.
\set ON_ERROR_STOP on
\set QUIET on
\o /dev/null

insert into auth.users (id, phone, is_anonymous) values
  ('00000000-0000-0000-0000-00000000de01', '254700001591', false), -- mechanic
  ('00000000-0000-0000-0000-00000000de09', '254700001599', false); -- admin
insert into public.profiles (id, role) values ('00000000-0000-0000-0000-00000000de09', 'admin');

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
create function pg_temp.open(p_code text, p_device text) returns text language sql as $$
  select public.open_demo_pass(p_code, p_device) ->> 'status';
$$;

-- 1. Only admins make passes; the name and end time are checked.
select pg_temp.as_user('00000000-0000-0000-0000-00000000de01');
set role authenticated;
select pg_temp.refused($$ select public.admin_create_demo_pass('Collins', now() + interval '1 day') $$,
  'a mechanic made a demo pass');
select pg_temp.refused($$ select public.admin_demo_passes() $$, 'a mechanic listed demo passes');
reset role;
set role anon;
select pg_temp.refused($$ select public.admin_create_demo_pass('Collins', now() + interval '1 day') $$,
  'anyone made a demo pass');
select pg_temp.refused($$ select * from public.demo_passes $$, 'anyone read the passes table');
reset role;

select pg_temp.as_user('00000000-0000-0000-0000-00000000de09');
set role authenticated;
select pg_temp.refused($$ select public.admin_create_demo_pass(' ', now() + interval '1 day') $$,
  'a pass with no name');
select pg_temp.refused($$ select public.admin_create_demo_pass('Collins', now() - interval '1 day') $$,
  'a pass that has already ended');
select pg_temp.refused($$ select public.admin_create_demo_pass('Collins', now() + interval '2 years') $$,
  'a pass of two years');
create temp table passes as
select public.admin_create_demo_pass('  Collins  ', now() + interval '30 days') as live,
       public.admin_create_demo_pass('Wanjiku', now() + interval '1 day') as soon;
reset role;
grant select on passes to anon, authenticated;

select pg_temp.check((select live ~ '^[A-Za-z0-9]{12}$' and live <> soon from passes),
  'codes are 12 letters and digits, each its own');
select pg_temp.check((select name = 'Collins' from public.demo_passes where code = (select live from passes)),
  'name kept without spaces');

-- 2. The first device keeps the link; another device is turned away.
set role anon;
select pg_temp.refused($$ select public.open_demo_pass((select live from passes), 'x') $$,
  'a device id that is too short');
select pg_temp.check(pg_temp.open((select live from passes), 'phone-aaaa-1111') = 'ok', 'first open');
select pg_temp.check(pg_temp.open((select live from passes), 'phone-aaaa-1111') = 'ok', 'same device again');
select pg_temp.check(pg_temp.open((select live from passes), 'laptop-bbbb-2222') = 'other_device',
  'second device turned away');
select pg_temp.check(pg_temp.open('NoSuchCode12', 'phone-aaaa-1111') = 'unknown', 'unknown code');
select pg_temp.check((public.open_demo_pass((select live from passes), 'phone-aaaa-1111') ->> 'name') = 'Collins',
  'open returns the name');
reset role;
select pg_temp.check((select opens = 3 and claimed_at is not null from public.demo_passes
                       where code = (select live from passes)), 'opens counted');

-- 3. The admin frees the device; the new laptop can then open it.
select pg_temp.as_user('00000000-0000-0000-0000-00000000de01');
set role authenticated;
select pg_temp.refused($$ select public.admin_free_demo_device((select live from passes)) $$,
  'a mechanic freed a device');
reset role;
select pg_temp.as_user('00000000-0000-0000-0000-00000000de09');
set role authenticated;
select public.admin_free_demo_device((select live from passes));
reset role;
set role anon;
select pg_temp.check(pg_temp.open((select live from passes), 'laptop-bbbb-2222') = 'ok',
  'new device after freeing');
select pg_temp.check(pg_temp.open((select live from passes), 'phone-aaaa-1111') = 'other_device',
  'old device turned away after freeing');
reset role;

-- 4. Ending a pass and a pass past its time.
select pg_temp.as_user('00000000-0000-0000-0000-00000000de09');
set role authenticated;
select public.admin_end_demo_pass((select live from passes));
select pg_temp.refused($$ select public.admin_end_demo_pass((select live from passes)) $$,
  'ended twice');
select pg_temp.check((select count(*) = 2 from public.admin_demo_passes()), 'admin lists both');
reset role;
update public.demo_passes set expires_at = now() - interval '1 minute' where code = (select soon from passes);
set role anon;
select pg_temp.check(pg_temp.open((select live from passes), 'laptop-bbbb-2222') = 'ended', 'ended pass');
select pg_temp.check(pg_temp.open((select soon from passes), 'phone-cccc-3333') = 'expired', 'expired pass');
reset role;
select pg_temp.check((select device_id is null from public.demo_passes where code = (select soon from passes)),
  'an expired pass is not claimed');

-- 5. Every admin step is in the activity log.
select pg_temp.check((select count(*) = 2 from public.admin_audit where action = 'demo.added'), 'adds logged');
select pg_temp.check((select count(*) = 1 from public.admin_audit where action = 'demo.device'), 'free logged');
select pg_temp.check((select count(*) = 1 from public.admin_audit where action = 'demo.ended'), 'end logged');
select pg_temp.check((select actor = '00000000-0000-0000-0000-00000000de09' from public.admin_audit
                       where action = 'demo.ended'), 'logged with the admin');

\o
select 'demo_passes: all checks passed';
