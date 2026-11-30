-- The admin's directory of mechanics and garages (migration 20261126000000).
-- Run with supabase/tests/run.sh.
\set ON_ERROR_STOP on
\set QUIET on
\o /dev/null

insert into auth.users (id, phone, is_anonymous) values
  ('00000000-0000-0000-0000-000000001da1', '254700001201', false), -- garage owner
  ('00000000-0000-0000-0000-000000001da2', '254700001202', false), -- mobile mechanic M1
  ('00000000-0000-0000-0000-000000001dd1', null, true),            -- car owner
  ('00000000-0000-0000-0000-000000001df1', '254700001209', false); -- admin
insert into public.profiles (id, role) values ('00000000-0000-0000-0000-000000001df1', 'admin');

-- Nyeri (36.95, -0.42). A garage, two mobile mechanics, and 120 more listings
-- in a made-up area so paging can be checked.
insert into public.providers (id, owner_user_id, type, display_name, business_phone, area, location, status, created_at) values
  ('ed000000-0000-0000-0000-0000000000a1', '00000000-0000-0000-0000-000000001da1', 'garage', 'Dedan Auto Garage', '+254700001201', 'Nyeri', 'SRID=4326;POINT(36.9500 -0.4200)', 'approved', now() - interval '3 days'),
  ('ed000000-0000-0000-0000-0000000000a2', '00000000-0000-0000-0000-000000001da2', 'mobile_mechanic', 'Wanjiru Mobile', '+254700001202', 'Nyeri', 'SRID=4326;POINT(36.9600 -0.4200)', 'pending', now() - interval '2 days'),
  ('ed000000-0000-0000-0000-0000000000a3', null, 'mobile_mechanic', 'Karuri Fixes', '+254700001203', 'Nyeri', 'SRID=4326;POINT(36.9700 -0.4200)', 'suspended', now() - interval '1 day');
insert into public.providers (type, display_name, business_phone, area, location, status, created_at)
select 'mobile_mechanic', 'Bulk mechanic ' || lpad(i::text, 3, '0'), '+2547100' || lpad(i::text, 5, '0'),
       'Testville', 'SRID=4326;POINT(36.0 -0.5)', 'approved', now() - make_interval(mins => i)
  from generate_series(1, 120) i;
insert into public.verification_checks (provider_id, kind, status) values
  ('ed000000-0000-0000-0000-0000000000a1', 'identity', 'passed'),
  ('ed000000-0000-0000-0000-0000000000a1', 'location', 'passed'),
  ('ed000000-0000-0000-0000-0000000000a2', 'location', 'passed');
-- The garage has a worker who can sign in, with a name to search for.
insert into public.memberships (provider_id, phone, full_name, role) values
  ('ed000000-0000-0000-0000-0000000000a1', '254700001201', 'Dedan Kimathi', 'owner'),
  ('ed000000-0000-0000-0000-0000000000a1', '254711223344', 'Njeri Wambui', 'worker');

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

-- 1. Nobody but an admin reads the directory or links a garage.
select pg_temp.as_user('00000000-0000-0000-0000-000000001dd1');
set role authenticated;
select pg_temp.refused($$ select * from public.admin_directory() $$, 'car owner read the directory');
select pg_temp.refused($$ select * from public.admin_directory_counts() $$, 'car owner read the counts');
select pg_temp.refused($$ select public.admin_link_garage('ed000000-0000-0000-0000-0000000000a2', 'ed000000-0000-0000-0000-0000000000a1') $$,
  'car owner linked a garage');
reset role;
select pg_temp.as_user('00000000-0000-0000-0000-000000001da2');
set role authenticated;
select pg_temp.refused($$ select * from public.admin_directory() $$, 'mechanic read the directory');
select pg_temp.refused($$ select public.admin_link_garage('ed000000-0000-0000-0000-0000000000a2', 'ed000000-0000-0000-0000-0000000000a1') $$,
  'mechanic linked themselves to a garage');
-- A direct write is skipped by the row rules (no error, nothing changes).
update public.providers set garage_id = 'ed000000-0000-0000-0000-0000000000a1'
 where id = 'ed000000-0000-0000-0000-0000000000a2';
reset role;
select pg_temp.check((select garage_id is null from public.providers
                       where id = 'ed000000-0000-0000-0000-0000000000a2'), 'mechanic wrote garage_id directly');
set role anon;
select pg_temp.refused($$ select * from public.admin_directory() $$, 'signed-out read the directory');
reset role;

select pg_temp.as_user('00000000-0000-0000-0000-000000001df1');
set role authenticated;
-- 2. Pages: 50 by default, at most 200, with the full total on every row.
select pg_temp.check((select count(*) = 50 and min(total_count) = 120
                        from public.admin_directory(p_area => 'Testville')), 'first page wrong');
select pg_temp.check((select count(*) = 20 from public.admin_directory(p_area => 'Testville', p_offset => 100)),
  'last page wrong');
select pg_temp.check((select count(*) = 120 from public.admin_directory(p_area => 'Testville', p_limit => 5000)),
  'page size not capped at 200');
-- Pages do not overlap or skip: newest first, in a stable order.
select pg_temp.check((select count(distinct id) = 120 from (
    select id from public.admin_directory(p_area => 'Testville', p_limit => 50, p_offset => 0)
    union all select id from public.admin_directory(p_area => 'Testville', p_limit => 50, p_offset => 50)
    union all select id from public.admin_directory(p_area => 'Testville', p_limit => 50, p_offset => 100)) x),
  'pages overlap or skip');
select pg_temp.check((select display_name = 'Bulk mechanic 001'
                        from public.admin_directory(p_area => 'Testville', p_limit => 1)), 'not newest first');
select pg_temp.check((select display_name = 'Bulk mechanic 120'
                        from public.admin_directory(p_area => 'Testville', p_sort => 'oldest', p_limit => 1)), 'oldest sort wrong');

-- 3. Filters: status, type, missing ID check.
select pg_temp.check((select count(*) = 1 from public.admin_directory('pending', p_area => 'Nyeri')), 'status filter');
select pg_temp.check((select count(*) = 1 from public.admin_directory(p_type => 'garage', p_area => 'Nyeri')), 'type filter');
select pg_temp.check((select count(*) = 2 from public.admin_directory(p_area => 'Nyeri', p_missing_id => true)),
  'missing ID filter');
-- 4. Search: name, a worker's name, a worker's phone in any form, the business phone.
select pg_temp.check((select array_agg(display_name) = '{Dedan Auto Garage}' from public.admin_directory(p_search => 'dedan')), 'name search');
select pg_temp.check((select array_agg(display_name) = '{Dedan Auto Garage}' from public.admin_directory(p_search => 'Njeri')), 'worker name search');
select pg_temp.check((select array_agg(display_name) = '{Dedan Auto Garage}' from public.admin_directory(p_search => '0711 223 344')), 'worker phone search');
select pg_temp.check((select array_agg(display_name) = '{Wanjiru Mobile}' from public.admin_directory(p_search => '+254700001202')), 'business phone search');
select pg_temp.check((select count(*) = 0 from public.admin_directory(p_area => 'Nyeri', p_search => '12')), 'two digits matched as a number');
-- 5. Each row: checks, people, availability. The garage shows 2 of 4 checks and 2 people.
select pg_temp.check((select checks_passed = 2 and checks_needed = 4 and identity_passed and people = 2
                             and availability = 'offline' and jobs_done = 0
                        from public.admin_directory(p_search => 'Dedan Auto')), 'garage row wrong');
-- 6. Counts per status for the tabs, with the same filters.
select pg_temp.check((select array_agg(n order by status) = '{1,1,1}' from public.admin_directory_counts(p_area => 'Nyeri')),
  'counts wrong');

-- 7. Linking: a mobile mechanic to a garage, shown both ways; and unlinking.
select public.admin_link_garage('ed000000-0000-0000-0000-0000000000a2', 'ed000000-0000-0000-0000-0000000000a1');
select pg_temp.check((select garage_name = 'Dedan Auto Garage' from public.admin_directory(p_search => 'Wanjiru')), 'garage name missing');
select pg_temp.check((select linked_mechanics = 1 from public.admin_directory(p_search => 'Dedan Auto')), 'linked count missing');
select pg_temp.check((select array_agg(display_name) = '{Wanjiru Mobile}'
                        from public.admin_directory(p_garage => 'ed000000-0000-0000-0000-0000000000a1')), 'garage team list wrong');
-- Wrong way round, to itself, or to a mechanic: refused.
select pg_temp.refused($$ select public.admin_link_garage('ed000000-0000-0000-0000-0000000000a1', 'ed000000-0000-0000-0000-0000000000a1') $$,
  'garage linked to itself');
select pg_temp.refused($$ select public.admin_link_garage('ed000000-0000-0000-0000-0000000000a3', 'ed000000-0000-0000-0000-0000000000a2') $$,
  'mechanic linked to a mechanic');
select public.admin_link_garage('ed000000-0000-0000-0000-0000000000a2', null);
select pg_temp.check((select garage_id is null from public.admin_directory(p_search => 'Wanjiru')), 'unlink failed');
reset role;

-- 8. Even an admin writing the table directly cannot link a garage to a garage.
select pg_temp.refused($$ update public.providers set garage_id = 'ed000000-0000-0000-0000-0000000000a1'
                          where id = 'ed000000-0000-0000-0000-0000000000a1' $$, 'garage linked to itself directly');

\o
\echo 'admin directory: all checks passed'
