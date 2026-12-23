-- WhatsApp taps (migration 20261223000000). Run with supabase/tests/run.sh.
\set ON_ERROR_STOP on
\set QUIET on
\o /dev/null

insert into auth.users (id, phone, is_anonymous) values
  ('00000000-0000-0000-0000-000000000e01', '254700000981', false), -- mechanic W1
  ('00000000-0000-0000-0000-000000000e02', '254700000982', false), -- mechanic W2
  ('00000000-0000-0000-0000-000000000e03', null, true);            -- owner

-- Kisumu (34.76, -0.09): away from the other test files.
insert into public.providers (id, owner_user_id, type, display_name, business_phone, area, location, service_radius_km, status) values
  ('e0000000-0000-0000-0000-0000000000a1', '00000000-0000-0000-0000-000000000e01', 'mobile_mechanic', 'W1', '+254700000981', 'Kisumu', 'SRID=4326;POINT(34.7600 -0.0900)', 5, 'approved'),
  ('e0000000-0000-0000-0000-0000000000a2', '00000000-0000-0000-0000-000000000e02', 'mobile_mechanic', 'W2', '+254700000982', 'Kisumu', 'SRID=4326;POINT(34.7700 -0.0900)', 5, 'approved');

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

-- A guest with no account logs a WhatsApp tap on W1.
select pg_temp.as_user(null);
set role anon;
insert into public.contact_events (provider_id, kind, area)
  values ('e0000000-0000-0000-0000-0000000000a1', 'whatsapp_tap', 'Kisumu');
reset role;

-- An owner logs one too, as themselves; not as someone else.
select pg_temp.as_user('00000000-0000-0000-0000-000000000e03');
set role authenticated;
insert into public.contact_events (provider_id, user_id, kind)
  values ('e0000000-0000-0000-0000-0000000000a1', '00000000-0000-0000-0000-000000000e03', 'whatsapp_tap');
select pg_temp.refused($$ insert into public.contact_events (provider_id, user_id, kind)
  values ('e0000000-0000-0000-0000-0000000000a1', '00000000-0000-0000-0000-000000000e01', 'whatsapp_tap') $$,
  'logged a tap as someone else');
-- The owner cannot read the log.
select pg_temp.check((select count(*) from public.contact_events) = 0, 'owner read the log');
reset role;

-- W1 sees both taps on their own listing; W2 sees none.
select pg_temp.as_user('00000000-0000-0000-0000-000000000e01');
set role authenticated;
select pg_temp.check((select count(*) from public.contact_events
  where provider_id = 'e0000000-0000-0000-0000-0000000000a1' and kind = 'whatsapp_tap') = 2,
  'mechanic did not see their WhatsApp taps');
reset role;
select pg_temp.as_user('00000000-0000-0000-0000-000000000e02');
set role authenticated;
select pg_temp.check((select count(*) from public.contact_events) = 0, 'another mechanic read the log');
reset role;

-- Calls and WhatsApp are told apart.
select pg_temp.check((select count(*) from public.contact_events
  where provider_id = 'e0000000-0000-0000-0000-0000000000a1' and kind = 'call_tap') = 0,
  'a WhatsApp tap counted as a call');

\o
\echo 'whatsapp taps: all checks passed'
