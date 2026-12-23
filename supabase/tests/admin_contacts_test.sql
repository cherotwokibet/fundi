-- Contacts per mechanic for the admin (migration 20261223010000).
-- Run with supabase/tests/run.sh.
\set ON_ERROR_STOP on
\set QUIET on
\o /dev/null

insert into auth.users (id, phone, is_anonymous) values
  ('00000000-0000-0000-0000-000000000f01', '254700000991', false), -- mechanic C1
  ('00000000-0000-0000-0000-000000000f02', '254700000992', false), -- mechanic C2
  ('00000000-0000-0000-0000-000000000f09', '254700000999', false); -- admin
insert into public.profiles (id, role) values ('00000000-0000-0000-0000-000000000f09', 'admin');

-- Eldoret (35.27, 0.51): away from the other test files.
insert into public.providers (id, owner_user_id, type, display_name, business_phone, area, location, service_radius_km, status) values
  ('f0000000-0000-0000-0000-0000000000a1', '00000000-0000-0000-0000-000000000f01', 'mobile_mechanic', 'C1', '+254700000991', 'Eldoret', 'SRID=4326;POINT(35.2700 0.5100)', 5, 'approved'),
  ('f0000000-0000-0000-0000-0000000000a2', '00000000-0000-0000-0000-000000000f02', 'garage', 'C2', '+254700000992', 'Eldoret', 'SRID=4326;POINT(35.2800 0.5100)', 0, 'approved');

-- C1: 2 calls, 3 WhatsApp, 1 helped today, and a call 30 days ago.
-- C2: 1 call today, and a profile view (not a contact).
insert into public.contact_events (provider_id, kind, created_at) values
  ('f0000000-0000-0000-0000-0000000000a1', 'call_tap', now()),
  ('f0000000-0000-0000-0000-0000000000a1', 'call_tap', now()),
  ('f0000000-0000-0000-0000-0000000000a1', 'whatsapp_tap', now()),
  ('f0000000-0000-0000-0000-0000000000a1', 'whatsapp_tap', now()),
  ('f0000000-0000-0000-0000-0000000000a1', 'whatsapp_tap', now()),
  ('f0000000-0000-0000-0000-0000000000a1', 'call_helped', now()),
  ('f0000000-0000-0000-0000-0000000000a1', 'call_tap', now() - interval '30 days'),
  ('f0000000-0000-0000-0000-0000000000a2', 'call_tap', now()),
  ('f0000000-0000-0000-0000-0000000000a2', 'profile_view', now());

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

-- The admin sees each mechanic's last 7 days, most contacted first.
select pg_temp.as_user('00000000-0000-0000-0000-000000000f09');
set role authenticated;
select pg_temp.check(
  (select (calls, whatsapp, helped) = (2, 3, 1) from public.admin_contacts(7)
    where provider_id = 'f0000000-0000-0000-0000-0000000000a1'),
  'C1 counts wrong (old call or kinds mixed up)');
select pg_temp.check(
  (select (calls, whatsapp, helped) = (1, 0, 0) from public.admin_contacts(7)
    where provider_id = 'f0000000-0000-0000-0000-0000000000a2'),
  'C2 counts wrong (a profile view counted)');
select pg_temp.check(
  (select array_agg(name order by calls + whatsapp desc) from public.admin_contacts(7)
    where area = 'Eldoret') = array['C1', 'C2'],
  'not most contacted first');
-- Over 31 days the old call counts too.
select pg_temp.check(
  (select calls from public.admin_contacts(31)
    where provider_id = 'f0000000-0000-0000-0000-0000000000a1') = 3,
  'a longer window missed the old call');
reset role;

-- A mechanic, a guest: refused.
select pg_temp.as_user('00000000-0000-0000-0000-000000000f01');
set role authenticated;
select pg_temp.refused($$ select * from public.admin_contacts(7) $$, 'a mechanic read the contacts');
reset role;
select pg_temp.as_user(null);
set role anon;
select pg_temp.refused($$ select * from public.admin_contacts(7) $$, 'a guest read the contacts');
reset role;

\o
\echo 'admin contacts: all checks passed'
