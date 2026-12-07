-- Stores with their own storefront and store admin (migration 20261128000000).
-- Run with supabase/tests/run.sh.
\set ON_ERROR_STOP on
\set QUIET on
\o /dev/null

insert into auth.users (id, phone, is_anonymous) values
  ('00000000-0000-0000-0000-000000001fa1', '254700001401', false), -- store A owner
  ('00000000-0000-0000-0000-000000001fa2', '254700001402', false), -- store A worker
  ('00000000-0000-0000-0000-000000001fb1', '254700001411', false), -- store B owner
  ('00000000-0000-0000-0000-000000001fc1', '254700001421', false), -- mechanic (buyer)
  ('00000000-0000-0000-0000-000000001fd1', null, true),            -- car owner
  ('00000000-0000-0000-0000-000000001ff1', '254700001429', false); -- admin
insert into public.profiles (id, role) values ('00000000-0000-0000-0000-000000001ff1', 'admin');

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

-- The admin adds two stores with the same name, and a mechanic.
select pg_temp.as_user('00000000-0000-0000-0000-000000001ff1');
set role authenticated;
create temp table ids as
select public.admin_create_shop('Nakuru Spares', '0700001401', 'Nakuru', -0.30, 36.07, '0700001401') as a,
       public.admin_create_shop('Nakuru Spares!', '0700001411', 'Nakuru', -0.31, 36.07, '0700001411') as b,
       public.admin_create_provider('mobile_mechanic', 'Nakuru Mobile', '0700001421', 'Nakuru',
         -0.30, 36.08, '0700001421') as mech;
select public.admin_add_member(null, (select a from ids), '0700001402', 'Worker A');
select public.admin_set_check((select mech from ids), 'identity', true);
select public.admin_set_status((select mech from ids), 'approved');
reset role;
grant select on ids to authenticated;
-- They sign in (links each number to what it was added to).
update public.memberships set user_id = u.id from auth.users u
 where u.phone = memberships.phone and memberships.phone like '2547000014%';

-- 1. Each store has its own address, made from its name and never taken twice.
select pg_temp.check((select slug = 'nakuru-spares' from public.parts_shops where id = (select a from ids)), 'slug A');
select pg_temp.check((select slug = 'nakuru-spares-2' from public.parts_shops where id = (select b from ids)), 'slug B');
select pg_temp.refused($$ update public.parts_shops set slug = 'Bad Slug!' where id = (select a from ids) $$, 'bad slug stored');

-- Store A lists three parts in two aisles; store B one.
select pg_temp.as_user('00000000-0000-0000-0000-000000001fa1');
set role authenticated;
insert into public.parts_listings (shop_id, title, makes, models, year_from, year_to, price_kes, stock_qty, category) values
  ((select a from ids), 'Brake pads front', '{Toyota}', 'Probox', 2014, 2022, 2500, 5, 'brakes'),
  ((select a from ids), 'Brake disc', '{Nissan}', 'Note', 2010, 2016, 4800, 0, 'brakes'),
  ((select a from ids), 'Oil filter', '{}', null, null, null, 450, 20, 'filters');
select pg_temp.refused($$ insert into public.parts_listings (shop_id, title, price_kes, category)
                          values ((select a from ids), 'Mystery part', 100, 'snacks') $$, 'unknown category');
reset role;
select pg_temp.as_user('00000000-0000-0000-0000-000000001fb1');
set role authenticated;
insert into public.parts_listings (shop_id, title, price_kes, stock_qty, category)
values ((select b from ids), 'Spark plug', 300, 10, 'engine');

-- 2. Shop people see only their own store: not B's parts, not its storefront.
select pg_temp.check((select count(*) = 1 from public.parts_listings), 'store B sees other shops'' parts');
select pg_temp.refused($$ select * from public.search_parts('brake') $$, 'shop owner searched every store');
select pg_temp.refused($$ select * from public.stores_list() $$, 'shop owner listed stores');
select pg_temp.refused($$ select * from public.store_by_slug('nakuru-spares') $$, 'shop owner opened another storefront');
select pg_temp.refused($$ select * from public.store_parts((select a from ids)) $$, 'shop owner read another store''s parts');
-- They can preview their own storefront.
select pg_temp.check((select is_mine and parts_count = 1 from public.store_by_slug('nakuru-spares-2')), 'own preview');
reset role;

-- 3. Car owners and signed-out people get nothing.
select pg_temp.as_user('00000000-0000-0000-0000-000000001fd1');
set role authenticated;
select pg_temp.refused($$ select * from public.stores_list() $$, 'car owner listed stores');
select pg_temp.refused($$ select * from public.store_by_slug('nakuru-spares') $$, 'car owner opened a store');
select pg_temp.check((select count(*) = 0 from public.parts_listings), 'car owner saw parts');
reset role;
set role anon;
select pg_temp.refused($$ select * from public.store_by_slug('nakuru-spares') $$, 'signed-out opened a store');
reset role;

-- 4. The mechanic shops: both stores, nearest first; one store by its address.
select pg_temp.as_user('00000000-0000-0000-0000-000000001fc1');
set role authenticated;
select pg_temp.check((select count(*) = 2 from public.stores_list('Nakuru')), 'store list');
select pg_temp.check((select name = 'Nakuru Spares' and parts_count = 2 and not is_mine
                        from public.store_by_slug('Nakuru-Spares ')), 'store by address');
select pg_temp.check((select count(*) = 0 from public.store_by_slug('no-such-store')), 'unknown address');
-- In stock first; the out-of-stock disc still shows, after.
select pg_temp.check((select array_agg(title order by ord) = '{Brake pads front,Brake disc}'
                        from (select title, row_number() over () ord
                                from public.store_parts((select a from ids), p_category => 'brakes')) x),
  'in stock first');
-- My car: a Toyota from 2016 sees the pads and the oil filter (fits all).
select pg_temp.check((select array_agg(title order by title) = '{Brake pads front,Oil filter}'
                        from public.store_parts((select a from ids), p_make => 'toyota', p_year => 2016)),
  'fitment filter');
select pg_temp.check((select count(*) = 1 and min(total_count) = 3
                        from public.store_parts((select a from ids), p_limit => 1)), 'paging total');
select pg_temp.check((select array_agg(category || '=' || n order by category) = '{brakes=2,filters=1}'
                        from public.store_categories((select a from ids))), 'category counts');
-- The mechanic cannot change a store or see its numbers.
select pg_temp.refused($$ select public.update_my_store((select a from ids), 'Mine now', null, null, true, 100, null) $$,
  'buyer changed a store');
select pg_temp.refused($$ select * from public.my_store_summary((select a from ids)) $$, 'buyer read store numbers');
select pg_temp.refused($$ select * from public.my_store_customers((select a from ids)) $$, 'buyer read store customers');
-- 5. Delivery only from a store that delivers.
select pg_temp.refused($$ select public.place_parts_order((select mech from ids),
  jsonb_build_array(jsonb_build_object('listing_id', (select id from public.parts_listings where title = 'Oil filter'), 'qty', 2)),
  null, 'delivery', 'Section 58, Nakuru') $$, 'delivery from a store that does not deliver');
reset role;

-- 6. Only the owner changes the storefront: not a worker, not another store.
select pg_temp.as_user('00000000-0000-0000-0000-000000001fa2');
set role authenticated;
select pg_temp.refused($$ select public.update_my_store((select a from ids), 'x', null, null, true, 100, null) $$,
  'worker changed the store');
-- Workers still see their own store's numbers.
select pg_temp.check((select parts_live = 2 from public.my_store_summary((select a from ids))), 'worker summary');
reset role;
select pg_temp.as_user('00000000-0000-0000-0000-000000001fb1');
set role authenticated;
select pg_temp.refused($$ select public.update_my_store((select a from ids), 'x', null, null, true, 100, null) $$,
  'other store changed store A');
select pg_temp.refused($$ select * from public.my_store_summary((select a from ids)) $$, 'other store read A''s numbers');
reset role;
select pg_temp.as_user('00000000-0000-0000-0000-000000001fa1');
set role authenticated;
select pg_temp.refused($$ select public.update_my_store((select a from ids), null, null, null, true, 9000, null) $$,
  'delivery fee over the cap');
select public.update_my_store((select a from ids), 'Genuine and ex-Japan parts', 'Mon–Sat 8–6',
  'Opposite Nakuru Total, Kenyatta Ave', true, 200, 'Within Nakuru town, same day');
reset role;

-- 7. Now delivery works: a place is needed, the fee is added, stock is held.
select pg_temp.as_user('00000000-0000-0000-0000-000000001fc1');
set role authenticated;
select pg_temp.refused($$ select public.place_parts_order((select mech from ids),
  jsonb_build_array(jsonb_build_object('listing_id', (select id from public.parts_listings where title = 'Oil filter'), 'qty', 2)),
  null, 'delivery', '  ') $$, 'delivery with no place');
select pg_temp.refused($$ select public.place_parts_order((select mech from ids),
  jsonb_build_array(jsonb_build_object('listing_id', (select id from public.parts_listings where title = 'Oil filter'), 'qty', 2)),
  null, 'by drone') $$, 'unknown fulfilment');
create temp table o1 as select public.place_parts_order((select mech from ids),
  jsonb_build_array(jsonb_build_object('listing_id', (select id from public.parts_listings where title = 'Oil filter'), 'qty', 2)),
  'Call when near', 'delivery', 'Section 58, Nakuru') as id;
select pg_temp.check((select total_kes = 1100 and delivery_fee_kes = 200 and fulfilment = 'delivery'
                             and delivery_place = 'Section 58, Nakuru'
                        from public.parts_orders where id = (select id from o1)), 'delivery order wrong');
-- Pickup is still the default, with no fee.
create temp table o2 as select public.place_parts_order((select mech from ids),
  jsonb_build_array(jsonb_build_object('listing_id', (select id from public.parts_listings where title = 'Brake pads front'), 'qty', 1))) as id;
select pg_temp.check((select total_kes = 2500 and fulfilment = 'pickup' and delivery_fee_kes = 0
                        from public.parts_orders where id = (select id from o2)), 'pickup order wrong');
reset role;

-- 8. The store sees its numbers and customers.
select pg_temp.as_user('00000000-0000-0000-0000-000000001fa1');
set role authenticated;
select public.update_parts_order((select id from o2), 'confirmed');
select public.update_parts_order((select id from o2), 'ready');
select public.update_parts_order((select id from o2), 'collected');
select pg_temp.check((select new_orders = 1 and sales_7d_kes = 2500 and orders_30d = 2 and customers_30d = 1
                        from public.my_store_summary((select a from ids))), 'store summary wrong');
select pg_temp.check((select name = 'Nakuru Mobile' and orders = 2 and spent_kes = 2500
                        from public.my_store_customers((select a from ids))), 'store customers wrong');
-- Popular: the pads sold, so they lead the store.
reset role;
select pg_temp.as_user('00000000-0000-0000-0000-000000001fc1');
set role authenticated;
select pg_temp.check((select title = 'Oil filter' and sold_30d = 2
                        from public.store_parts((select a from ids), p_sort => 'popular', p_limit => 1)),
  'popular sort');
reset role;

\o
\echo 'stores: all checks passed'
