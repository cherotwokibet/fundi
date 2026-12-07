-- Store parts on quotes, ordered for the job (migration 20261129000000).
-- Run with supabase/tests/run.sh.
\set ON_ERROR_STOP on
\set QUIET on
\o /dev/null

insert into auth.users (id, phone, is_anonymous) values
  ('00000000-0000-0000-0000-000000002aa1', '254700001501', false), -- mechanic G1
  ('00000000-0000-0000-0000-000000002aa2', '254700001502', false), -- mechanic G2
  ('00000000-0000-0000-0000-000000002ab1', '254700001511', false), -- store owner
  ('00000000-0000-0000-0000-000000002ab2', '254700001512', false), -- paused store owner
  ('00000000-0000-0000-0000-000000002ad1', null, true),            -- car owner
  ('00000000-0000-0000-0000-000000002af1', '254700001519', false); -- admin
insert into public.profiles (id, role) values ('00000000-0000-0000-0000-000000002af1', 'admin');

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

-- Garissa (39.64, -0.45). Two mechanics, two stores (one paused), set up by the admin.
select pg_temp.as_user('00000000-0000-0000-0000-000000002af1');
set role authenticated;
create temp table ids as
select public.admin_create_provider('mobile_mechanic', 'G1 Mobile', '0700001501', 'Garissa', -0.45, 39.64, '0700001501') as g1,
       public.admin_create_provider('mobile_mechanic', 'G2 Mobile', '0700001502', 'Garissa', -0.45, 39.65, '0700001502') as g2,
       public.admin_create_shop('Garissa Spares', '0700001511', 'Garissa', -0.45, 39.64, '0700001511') as shop,
       public.admin_create_shop('Closed Spares', '0700001512', 'Garissa', -0.45, 39.64, '0700001512') as closed;
select public.admin_set_check((select g1 from ids), 'identity', true);
select public.admin_set_check((select g2 from ids), 'identity', true);
select public.admin_set_status((select g1 from ids), 'approved');
select public.admin_set_status((select g2 from ids), 'approved');
reset role;
grant select on ids to authenticated;
update public.memberships set user_id = u.id from auth.users u
 where u.phone = memberships.phone and memberships.phone like '2547000015%';
update public.providers p set owner_user_id = m.user_id from public.memberships m
 where m.provider_id = p.id and m.role = 'owner' and p.id in ((select g1 from ids), (select g2 from ids));
insert into public.availability (provider_id, status, expires_at)
values ((select g1 from ids), 'available', now() + interval '1 hour');
insert into public.parts_listings (shop_id, title, price_kes, stock_qty, category) values
  ((select shop from ids), 'Garissa brake pads', 3000, 5, 'brakes'),
  ((select closed from ids), 'Closed shop pads', 1000, 5, 'brakes');
update public.parts_shops set status = 'suspended' where id = (select closed from ids);
create temp table parts as
select (select id from public.parts_listings where title = 'Garissa brake pads') as pads,
       (select id from public.parts_listings where title = 'Closed shop pads') as closed_pads;
grant select on parts to authenticated;

-- The owner sends G1 a request; G1 takes it.
select pg_temp.as_user('00000000-0000-0000-0000-000000002ad1');
set role authenticated;
insert into public.service_requests (id, user_id, provider_id, mode, location, area, car_make)
values ('fa300000-0000-0000-0000-000000000001', '00000000-0000-0000-0000-000000002ad1', (select g1 from ids),
        'come_to_me', 'SRID=4326;POINT(39.64 -0.45)', 'Garissa', 'Toyota');
reset role;
select pg_temp.as_user('00000000-0000-0000-0000-000000002aa1');
set role authenticated;
select public.respond_to_request('fa300000-0000-0000-0000-000000000001', true);

-- 1. A store part only on a Part line, and only from an open store.
select pg_temp.refused(format($$ select public.send_quote('fa300000-0000-0000-0000-000000000001',
  '[{"kind": "labour", "description": "Fit pads", "qty": 1, "unit_price_kes": 800, "listing_id": "%s"}]') $$,
  (select pads from parts)), 'store part on a labour line');
select pg_temp.refused(format($$ select public.send_quote('fa300000-0000-0000-0000-000000000001',
  '[{"kind": "part", "description": "Pads", "qty": 1, "unit_price_kes": 1000, "listing_id": "%s"}]') $$,
  (select closed_pads from parts)), 'part from a paused store');
-- 2. The quote: labour, a store part (marked up a little), and a part bought elsewhere.
select public.send_quote('fa300000-0000-0000-0000-000000000001', jsonb_build_array(
  jsonb_build_object('kind', 'labour', 'description', 'Fit front pads', 'qty', 1, 'unit_price_kes', 800),
  jsonb_build_object('kind', 'part', 'description', 'Garissa brake pads', 'qty', 1, 'unit_price_kes', 3200,
                     'listing_id', (select pads from parts)),
  jsonb_build_object('kind', 'part', 'description', 'Brake cleaner', 'qty', 1, 'unit_price_kes', 400)));
reset role;
select pg_temp.check((select count(*) = 1 and min(unit_price_kes) = 3200
                        from public.quote_lines where listing_id = (select pads from parts)), 'store line not kept');
select pg_temp.check((select total_kes = 4400 from public.quotes
                       where request_id = 'fa300000-0000-0000-0000-000000000001' and status = 'sent'), 'total wrong');
-- 3. The owner sees which line comes from a store.
select pg_temp.as_user('00000000-0000-0000-0000-000000002ad1');
set role authenticated;
select pg_temp.check((select count(*) = 1 from public.quote_lines where listing_id is not null), 'owner cannot see the store line');
select public.respond_to_quote((select id from public.quotes
                                 where request_id = 'fa300000-0000-0000-0000-000000000001' and status = 'sent'), true);
reset role;

-- 4. Orders for a job: only for one this mechanic took.
select pg_temp.as_user('00000000-0000-0000-0000-000000002aa2');
set role authenticated;
select pg_temp.refused(format($$ select public.place_parts_order(%L,
  jsonb_build_array(jsonb_build_object('listing_id', %L, 'qty', 1)), null, 'pickup', null,
  'fa300000-0000-0000-0000-000000000001') $$, (select g2 from ids), (select pads from parts)),
  'ordered for someone else''s job');
reset role;
select pg_temp.as_user('00000000-0000-0000-0000-000000002aa1');
set role authenticated;
select pg_temp.refused(format($$ select public.place_parts_order(%L,
  jsonb_build_array(jsonb_build_object('listing_id', %L, 'qty', 1)), null, 'pickup', null,
  'fa300000-0000-0000-0000-0000000000ff') $$, (select g1 from ids), (select pads from parts)),
  'ordered for a job that does not exist');
create temp table o as select public.place_parts_order((select g1 from ids),
  jsonb_build_array(jsonb_build_object('listing_id', (select pads from parts), 'qty', 1)),
  'For the Toyota job', 'pickup', null, 'fa300000-0000-0000-0000-000000000001') as id;
select pg_temp.check((select request_id = 'fa300000-0000-0000-0000-000000000001' and total_kes = 3000
                        from public.parts_orders where id = (select id from o)), 'job order wrong');
-- Without a job it still works, as before.
select public.place_parts_order((select g1 from ids),
  jsonb_build_array(jsonb_build_object('listing_id', (select pads from parts), 'qty', 1)));
reset role;

-- 5. A part removed from the store later leaves the quote as it was.
delete from public.parts_listings where id = (select closed_pads from parts);
select pg_temp.check((select count(*) = 3 from public.quote_lines ql join public.quotes q on q.id = ql.quote_id
                       where q.request_id = 'fa300000-0000-0000-0000-000000000001' and q.status = 'approved'),
  'quote changed');

\o
\echo 'parts on quotes: all checks passed'
