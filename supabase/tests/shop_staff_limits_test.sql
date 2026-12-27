-- Counter staff limits (migration 20261227000000). Run with supabase/tests/run.sh.
\set ON_ERROR_STOP on
\set QUIET on
\o /dev/null

insert into auth.users (id, phone, is_anonymous) values
  ('00000000-0000-0000-0000-000000000a51', '254700000891', false), -- shop owner
  ('00000000-0000-0000-0000-000000000a52', '254700000892', false), -- counter staff
  ('00000000-0000-0000-0000-000000000a53', '254700000893', false), -- buyer
  ('00000000-0000-0000-0000-000000000a54', '254700000894', false); -- someone else

-- Nanyuki (37.07, 0.01): away from the other test files.
insert into public.providers (id, owner_user_id, type, display_name, business_phone, area, location, service_radius_km, status) values
  ('a5000000-0000-0000-0000-0000000000b1', '00000000-0000-0000-0000-000000000a53', 'mobile_mechanic', 'Buyer', '+254700000893', 'Nanyuki', 'SRID=4326;POINT(37.0700 0.0100)', 5, 'approved');
insert into public.parts_shops (id, name, business_phone, area, location) values
  ('a5000000-0000-0000-0000-0000000000a1', 'Nanyuki Spares', '+254700000890', 'Nanyuki', 'SRID=4326;POINT(37.0710 0.0100)');
insert into public.memberships (shop_id, phone, role, user_id) values
  ('a5000000-0000-0000-0000-0000000000a1', '254700000891', 'owner', '00000000-0000-0000-0000-000000000a51'),
  ('a5000000-0000-0000-0000-0000000000a1', '254700000892', 'worker', '00000000-0000-0000-0000-000000000a52');
insert into public.parts_orders (shop_id, provider_id, placed_by, status, total_kes, created_at) values
  ('a5000000-0000-0000-0000-0000000000a1', 'a5000000-0000-0000-0000-0000000000b1', '00000000-0000-0000-0000-000000000a53', 'collected', 1500, now() - interval '1 day'),
  ('a5000000-0000-0000-0000-0000000000a1', 'a5000000-0000-0000-0000-0000000000b1', '00000000-0000-0000-0000-000000000a53', 'placed', 700, now());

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

-- The owner sees sales, buyers and the customer list.
select pg_temp.as_user('00000000-0000-0000-0000-000000000a51');
set role authenticated;
select pg_temp.check((select sales_7d_kes from public.my_store_summary('a5000000-0000-0000-0000-0000000000a1')) = 1500,
  'owner did not see sales');
select pg_temp.check((select customers_30d from public.my_store_summary('a5000000-0000-0000-0000-0000000000a1')) = 1,
  'owner did not see buyer count');
select pg_temp.check((select count(*) from public.my_store_customers('a5000000-0000-0000-0000-0000000000a1')) = 1,
  'owner did not see customers');
reset role;

-- Counter staff see the work counts, not the money or the buyers.
select pg_temp.as_user('00000000-0000-0000-0000-000000000a52');
set role authenticated;
select pg_temp.check((select new_orders from public.my_store_summary('a5000000-0000-0000-0000-0000000000a1')) = 1,
  'staff did not see new orders');
select pg_temp.check((select sales_7d_kes is null and sales_30d_kes is null and orders_30d is null
  and customers_30d is null from public.my_store_summary('a5000000-0000-0000-0000-0000000000a1')),
  'staff saw sales totals');
select pg_temp.refused($$ select * from public.my_store_customers('a5000000-0000-0000-0000-0000000000a1') $$,
  'staff read the customer list');
-- They still see the orders they work on.
select pg_temp.check((select count(*) from public.parts_orders
  where shop_id = 'a5000000-0000-0000-0000-0000000000a1') = 2, 'staff lost the orders');
reset role;

-- Someone else sees neither.
select pg_temp.as_user('00000000-0000-0000-0000-000000000a54');
set role authenticated;
select pg_temp.refused($$ select * from public.my_store_summary('a5000000-0000-0000-0000-0000000000a1') $$,
  'a stranger read the summary');
select pg_temp.refused($$ select * from public.my_store_customers('a5000000-0000-0000-0000-0000000000a1') $$,
  'a stranger read the customers');
reset role;

\o
\echo 'shop staff limits: all checks passed'
