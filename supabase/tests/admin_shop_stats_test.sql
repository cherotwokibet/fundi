-- Numbers per parts shop for the admin (migration 20261223020000).
-- Run with supabase/tests/run.sh.
\set ON_ERROR_STOP on
\set QUIET on
\o /dev/null

insert into auth.users (id, phone, is_anonymous) values
  ('00000000-0000-0000-0000-000000000c51', '254700000951', false), -- buyer B1
  ('00000000-0000-0000-0000-000000000c52', '254700000952', false), -- buyer B2
  ('00000000-0000-0000-0000-000000000c59', '254700000959', false); -- admin
insert into public.profiles (id, role) values ('00000000-0000-0000-0000-000000000c59', 'admin');

-- Machakos (37.26, -1.52): away from the other test files.
insert into public.providers (id, owner_user_id, type, display_name, business_phone, area, location, service_radius_km, status) values
  ('c5000000-0000-0000-0000-0000000000b1', '00000000-0000-0000-0000-000000000c51', 'mobile_mechanic', 'B1', '+254700000951', 'Machakos', 'SRID=4326;POINT(37.2600 -1.5200)', 5, 'approved'),
  ('c5000000-0000-0000-0000-0000000000b2', '00000000-0000-0000-0000-000000000c52', 'garage', 'B2', '+254700000952', 'Machakos', 'SRID=4326;POINT(37.2700 -1.5200)', 0, 'approved');
insert into public.parts_shops (id, name, business_phone, area, location) values
  ('c5000000-0000-0000-0000-0000000000a1', 'Busy Spares', '+254700000955', 'Machakos', 'SRID=4326;POINT(37.2650 -1.5200)'),
  ('c5000000-0000-0000-0000-0000000000a2', 'Quiet Spares', '+254700000956', 'Machakos', 'SRID=4326;POINT(37.2660 -1.5200)');

-- Busy Spares, last 30 days: B1 collected 1,000 and 2,000; B2 has 500 open
-- and a cancelled 9,000. 40 days ago B2 collected 7,000 (outside the window).
insert into public.parts_orders (shop_id, provider_id, placed_by, status, total_kes, created_at) values
  ('c5000000-0000-0000-0000-0000000000a1', 'c5000000-0000-0000-0000-0000000000b1', '00000000-0000-0000-0000-000000000c51', 'collected', 1000, now() - interval '2 days'),
  ('c5000000-0000-0000-0000-0000000000a1', 'c5000000-0000-0000-0000-0000000000b1', '00000000-0000-0000-0000-000000000c51', 'collected', 2000, now() - interval '10 days'),
  ('c5000000-0000-0000-0000-0000000000a1', 'c5000000-0000-0000-0000-0000000000b2', '00000000-0000-0000-0000-000000000c52', 'confirmed', 500, now() - interval '1 hour'),
  ('c5000000-0000-0000-0000-0000000000a1', 'c5000000-0000-0000-0000-0000000000b2', '00000000-0000-0000-0000-000000000c52', 'cancelled', 9000, now()),
  ('c5000000-0000-0000-0000-0000000000a1', 'c5000000-0000-0000-0000-0000000000b2', '00000000-0000-0000-0000-000000000c52', 'collected', 7000, now() - interval '40 days');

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

select pg_temp.as_user('00000000-0000-0000-0000-000000000c59');
set role authenticated;
select pg_temp.check(
  (select (orders, sales_kes, buyers, open_orders) = (3, 3000, 2, 1)
     from public.admin_shop_stats(30)
    where shop_id = 'c5000000-0000-0000-0000-0000000000a1'),
  'busy shop numbers wrong (cancelled or old orders counted?)');
select pg_temp.check(
  (select last_order_at > now() - interval '2 hours'
     from public.admin_shop_stats(30)
    where shop_id = 'c5000000-0000-0000-0000-0000000000a1'),
  'last order is the cancelled one or missing');
-- A shop with no orders is still listed, with zeros.
select pg_temp.check(
  (select (orders, sales_kes, buyers, open_orders, last_order_at) is not distinct from (0, 0, 0, 0, null::timestamptz)
     from public.admin_shop_stats(30)
    where shop_id = 'c5000000-0000-0000-0000-0000000000a2'),
  'quiet shop missing or not zero');
-- 60 days takes in the old order.
select pg_temp.check(
  (select sales_kes from public.admin_shop_stats(60)
    where shop_id = 'c5000000-0000-0000-0000-0000000000a1') = 10000,
  'a longer window missed the old sale');
reset role;

-- A mechanic, a guest: refused.
select pg_temp.as_user('00000000-0000-0000-0000-000000000c51');
set role authenticated;
select pg_temp.refused($$ select * from public.admin_shop_stats(30) $$, 'a mechanic read shop numbers');
reset role;
select pg_temp.as_user(null);
set role anon;
select pg_temp.refused($$ select * from public.admin_shop_stats(30) $$, 'a guest read shop numbers');
reset role;

\o
\echo 'admin shop numbers: all checks passed'
