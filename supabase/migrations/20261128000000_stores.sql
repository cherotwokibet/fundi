-- Fundi — each parts shop becomes a store with its own storefront.
--
-- The admin adds a store (as before). It gets its own address, a slug made
-- from its name: <site>/store/<slug>. Its people run it from the store admin
-- (<site>/parts): orders, products, customers, and the storefront's details
-- (about, opening hours, pickup, delivery and its fee).
--
-- Who may shop: only people at approved garages and mobile mechanics (and
-- admins). Parts shop staff see their own store only, not other shops'
-- catalogues or prices. Car owners never see any of it.
--
-- Rules (here, not in the app):
--   * browsing stores and parts: buyers (garage and mechanic people) and admins;
--     a shop's own people see their own store;
--   * a store's details: its owner (not workers) and admins;
--   * delivery only from a store that delivers, to a place given, with the
--     store's fee added to the order total;
--   * a store's summary and customers: its own people and admins.

-- ---------------------------------------------------------------------------
-- Store details
-- ---------------------------------------------------------------------------
create or replace function public.slugify(p text)
returns text
language sql immutable set search_path = public
as $$
  select left(trim(both '-' from regexp_replace(lower(coalesce(p, '')), '[^a-z0-9]+', '-', 'g')), 40);
$$;

-- The slug, or the slug with -2, -3... when it is taken.
create or replace function public._free_slug(p_base text, p_shop uuid default null)
returns text
language plpgsql stable security definer set search_path = public
as $$
declare
  v_base text := coalesce(nullif(public.slugify(p_base), ''), 'store');
  v_try text := v_base;
  n integer := 1;
begin
  if length(v_base) < 3 then v_base := v_base || '-store'; v_try := v_base; end if;
  while exists (select 1 from public.parts_shops where slug = v_try and id is distinct from p_shop) loop
    n := n + 1;
    v_try := left(v_base, 36) || '-' || n;
  end loop;
  return v_try;
end;
$$;
revoke execute on function public._free_slug(text, uuid) from public, anon, authenticated;

alter table public.parts_shops
  add column slug text,
  add column about text check (about is null or length(about) <= 300),
  add column hours text check (hours is null or length(hours) <= 80),
  add column pickup_note text check (pickup_note is null or length(pickup_note) <= 200),
  add column delivers boolean not null default false,
  add column delivery_fee_kes integer not null default 0 check (delivery_fee_kes between 0 and 5000),
  add column delivery_note text check (delivery_note is null or length(delivery_note) <= 200);

update public.parts_shops set slug = public._free_slug(name, id) where slug is null;
alter table public.parts_shops
  alter column slug set not null,
  add constraint parts_shops_slug_format check (slug ~ '^[a-z0-9]+(-[a-z0-9]+)*$' and length(slug) between 3 and 40);
create unique index parts_shops_slug_idx on public.parts_shops (slug);

create or replace function public.set_shop_slug()
returns trigger
language plpgsql security definer set search_path = public
as $$
begin
  if new.slug is null or new.slug = '' then
    new.slug := public._free_slug(new.name, new.id);
  end if;
  return new;
end;
$$;
revoke execute on function public.set_shop_slug() from public, anon, authenticated;
create trigger parts_shops_slug before insert on public.parts_shops
  for each row execute function public.set_shop_slug();

-- Part categories: the aisles of a store.
alter table public.parts_listings
  add column category text not null default 'other'
    check (category in ('engine', 'brakes', 'suspension', 'electrical', 'filters', 'cooling',
                        'transmission', 'body', 'tyres', 'other'));
create index parts_listings_shop_cat_idx on public.parts_listings (shop_id, category) where active;

-- Pickup or delivery.
alter table public.parts_orders
  add column fulfilment text not null default 'pickup' check (fulfilment in ('pickup', 'delivery')),
  add column delivery_place text check (delivery_place is null or length(delivery_place) <= 200),
  add column delivery_fee_kes integer not null default 0 check (delivery_fee_kes >= 0);

-- ---------------------------------------------------------------------------
-- Who may shop: people at approved garages and mobile mechanics, and admins.
-- ---------------------------------------------------------------------------
create or replace function public.is_buyer()
returns boolean
language sql stable security definer set search_path = public
as $$
  select public.is_admin() or exists (
    select 1 from public.memberships m
      join public.providers p on p.id = m.provider_id
     where m.user_id = auth.uid() and m.active and p.status = 'approved');
$$;
revoke execute on function public.is_buyer() from public, anon;
grant execute on function public.is_buyer() to authenticated;

alter policy shops_read on public.parts_shops
  using (public.is_admin() or public.is_shop_member(id)
         or (status = 'active' and public.is_buyer()));
alter policy listings_read on public.parts_listings
  using (public.is_admin() or public.is_shop_member(shop_id)
         or (active and public.is_buyer()
             and exists (select 1 from public.parts_shops s
                          where s.id = shop_id and s.status = 'active')));
alter policy parts_photo_read on storage.objects
  using (bucket_id = 'parts' and (public.is_buyer() or public.is_shop_member_path(name)));

-- The search across every store, now for buyers only.
create or replace function public.search_parts(
  p_query text default null,
  p_make text default null,
  p_limit integer default 50
)
returns table (
  id uuid,
  title text,
  part_number text,
  makes text[],
  models text,
  year_from integer,
  year_to integer,
  condition public.part_condition,
  price_kes integer,
  stock_qty integer,
  photo_path text,
  shop_id uuid,
  shop_name text,
  shop_phone text,
  shop_area text,
  distance_km double precision
)
language plpgsql stable security definer set search_path = public, extensions
as $$
declare
  v_here extensions.geography;
  q text := nullif(trim(coalesce(p_query, '')), '');
begin
  if not public.is_buyer() then
    raise exception 'Parts are for registered garages and mechanics'
      using errcode = '42501';
  end if;
  select p.location into v_here
    from public.memberships m join public.providers p on p.id = m.provider_id
   where m.user_id = auth.uid() and m.active and p.status = 'approved'
   order by m.role, m.created_at limit 1;
  return query
    select l.id, l.title, l.part_number, l.makes, l.models, l.year_from, l.year_to,
           l.condition, l.price_kes, l.stock_qty, l.photo_path,
           s.id, s.name, s.business_phone, s.area,
           case when v_here is null or s.location is null then null
                else round((st_distance(s.location, v_here) / 1000.0)::numeric, 1)::double precision end
      from public.parts_listings l
      join public.parts_shops s on s.id = l.shop_id
     where l.active and l.stock_qty > 0 and s.status = 'active'
       and (q is null
            or l.title ilike '%' || q || '%'
            or l.part_number ilike '%' || q || '%'
            or l.models ilike '%' || q || '%')
       and (nullif(trim(coalesce(p_make, '')), '') is null
            or cardinality(l.makes) = 0
            or exists (select 1 from unnest(l.makes) mk where lower(mk) = lower(trim(p_make))))
     order by case when v_here is null or s.location is null then 1 else 0 end,
              st_distance(s.location, v_here) nulls last, l.price_kes
     limit least(greatest(coalesce(p_limit, 50), 1), 200);
end;
$$;

-- ---------------------------------------------------------------------------
-- The storefront
-- ---------------------------------------------------------------------------
-- Every open store, nearest first, for the store list.
create or replace function public.stores_list(p_query text default null)
returns table (
  id uuid, name text, slug text, area text, business_phone text, about text, hours text,
  delivers boolean, delivery_fee_kes integer, parts_count integer, distance_km double precision
)
language plpgsql stable security definer set search_path = public, extensions
as $$
declare
  v_here extensions.geography;
  q text := nullif(trim(coalesce(p_query, '')), '');
begin
  if not public.is_buyer() then
    raise exception 'Stores are for registered garages and mechanics' using errcode = '42501';
  end if;
  select p.location into v_here
    from public.memberships m join public.providers p on p.id = m.provider_id
   where m.user_id = auth.uid() and m.active and p.status = 'approved'
   order by m.role, m.created_at limit 1;
  return query
    select s.id, s.name, s.slug, s.area, s.business_phone, s.about, s.hours,
           s.delivers, s.delivery_fee_kes,
           (select count(*)::int from public.parts_listings l
             where l.shop_id = s.id and l.active and l.stock_qty > 0),
           case when v_here is null or s.location is null then null
                else round((st_distance(s.location, v_here) / 1000.0)::numeric, 1)::double precision end
      from public.parts_shops s
     where s.status = 'active'
       and (q is null or s.name ilike '%' || q || '%' or s.area ilike '%' || q || '%')
     order by st_distance(s.location, v_here) nulls last, s.name;
end;
$$;

-- One store by its address. Buyers and admins see open stores; a store's own
-- people can preview theirs. Empty when there is no such store to show.
create or replace function public.store_by_slug(p_slug text)
returns table (
  id uuid, name text, slug text, area text, business_phone text, about text, hours text,
  pickup_note text, delivers boolean, delivery_fee_kes integer, delivery_note text,
  status public.shop_status, parts_count integer, is_mine boolean
)
language plpgsql stable security definer set search_path = public
as $$
declare
  s public.parts_shops;
  v_mine boolean;
begin
  select * into s from public.parts_shops where parts_shops.slug = lower(trim(coalesce(p_slug, '')));
  v_mine := s.id is not null and public.is_shop_member(s.id);
  if not (public.is_buyer() or v_mine) then
    raise exception 'Stores are for registered garages and mechanics' using errcode = '42501';
  end if;
  if s.id is null or (s.status <> 'active' and not v_mine and not public.is_admin()) then
    return;
  end if;
  return query select s.id, s.name, s.slug, s.area, s.business_phone, s.about, s.hours,
    s.pickup_note, s.delivers, s.delivery_fee_kes, s.delivery_note, s.status,
    (select count(*)::int from public.parts_listings l where l.shop_id = s.id and l.active and l.stock_qty > 0),
    v_mine;
end;
$$;

-- A store's parts, a page at a time. In stock first; out of stock after, so
-- buyers can see the store carries it. Sold in the last 30 days for "popular".
create or replace function public.store_parts(
  p_shop uuid,
  p_query text default null,
  p_category text default null,
  p_make text default null,
  p_year integer default null,
  p_sort text default 'popular',    -- popular | price_low | price_high | newest
  p_limit integer default 40,
  p_offset integer default 0
)
returns table (
  id uuid, title text, part_number text, makes text[], models text, year_from integer,
  year_to integer, condition public.part_condition, price_kes integer, stock_qty integer,
  photo_path text, category text, sold_30d integer, total_count bigint
)
language plpgsql stable security definer set search_path = public
as $$
declare
  q text := nullif(trim(coalesce(p_query, '')), '');
  v_make text := nullif(lower(trim(coalesce(p_make, ''))), '');
begin
  if not (public.is_buyer() or public.is_shop_member(p_shop)) then
    raise exception 'Stores are for registered garages and mechanics' using errcode = '42501';
  end if;
  if not public.is_shop_member(p_shop) and not public.is_admin()
     and not exists (select 1 from public.parts_shops s where s.id = p_shop and s.status = 'active') then
    return;
  end if;
  return query
    with hits as (
      select l.*,
             (select coalesce(sum(i.qty), 0)::int from public.parts_order_items i
                join public.parts_orders o on o.id = i.order_id
               where i.listing_id = l.id and o.status <> 'cancelled'
                 and o.created_at > now() - interval '30 days') as sold
        from public.parts_listings l
       where l.shop_id = p_shop and l.active
         and (p_category is null or l.category = p_category)
         and (q is null or l.title ilike '%' || q || '%' or l.part_number ilike '%' || q || '%'
              or l.models ilike '%' || q || '%')
         and (v_make is null or cardinality(l.makes) = 0
              or exists (select 1 from unnest(l.makes) mk where lower(mk) = v_make))
         and (p_year is null
              or ((l.year_from is null or l.year_from <= p_year) and (l.year_to is null or l.year_to >= p_year)))
    )
    select h.id, h.title, h.part_number, h.makes, h.models, h.year_from, h.year_to,
           h.condition, h.price_kes, h.stock_qty, h.photo_path, h.category, h.sold,
           count(*) over ()
      from hits h
     order by (h.stock_qty > 0) desc,
              case when p_sort = 'price_low' then h.price_kes end asc,
              case when p_sort = 'price_high' then h.price_kes end desc,
              case when p_sort = 'newest' then h.created_at end desc,
              case when p_sort = 'popular' then h.sold end desc,
              h.title, h.id
     limit least(greatest(coalesce(p_limit, 40), 1), 200)
    offset greatest(coalesce(p_offset, 0), 0);
end;
$$;

-- How many parts in each aisle, for the category chips.
create or replace function public.store_categories(p_shop uuid)
returns table (category text, n integer)
language plpgsql stable security definer set search_path = public
as $$
begin
  if not (public.is_buyer() or public.is_shop_member(p_shop)) then
    raise exception 'Stores are for registered garages and mechanics' using errcode = '42501';
  end if;
  return query
    select l.category, count(*)::int from public.parts_listings l
     where l.shop_id = p_shop and l.active
     group by l.category order by count(*) desc, l.category;
end;
$$;

-- ---------------------------------------------------------------------------
-- The store admin
-- ---------------------------------------------------------------------------
-- The store owner (or an admin) changes the storefront's details.
create or replace function public.update_my_store(
  p_shop uuid,
  p_about text,
  p_hours text,
  p_pickup_note text,
  p_delivers boolean,
  p_delivery_fee_kes integer,
  p_delivery_note text
)
returns void
language plpgsql security definer set search_path = public
as $$
begin
  if not (public.is_admin() or exists (
      select 1 from public.memberships m join public.parts_shops s on s.id = m.shop_id
       where m.shop_id = p_shop and m.user_id = auth.uid() and m.active and m.role = 'owner'
         and s.status = 'active')) then
    raise exception 'Only the store''s owner can change its details' using errcode = '42501';
  end if;
  if coalesce(p_delivery_fee_kes, 0) not between 0 and 5000 then
    raise exception 'The delivery fee must be between KES 0 and 5,000';
  end if;
  update public.parts_shops
     set about = nullif(trim(coalesce(p_about, '')), ''),
         hours = nullif(trim(coalesce(p_hours, '')), ''),
         pickup_note = nullif(trim(coalesce(p_pickup_note, '')), ''),
         delivers = coalesce(p_delivers, false),
         delivery_fee_kes = case when coalesce(p_delivers, false) then coalesce(p_delivery_fee_kes, 0) else 0 end,
         delivery_note = nullif(trim(coalesce(p_delivery_note, '')), '')
   where id = p_shop;
end;
$$;

-- The numbers on the store admin's home.
create or replace function public.my_store_summary(p_shop uuid)
returns table (
  new_orders integer, to_prepare integer, waiting_pickup integer, sales_7d_kes integer,
  sales_30d_kes integer, orders_30d integer, customers_30d integer, low_stock integer,
  parts_live integer
)
language plpgsql stable security definer set search_path = public
as $$
begin
  if not (public.is_shop_member(p_shop) or public.is_admin()) then
    raise exception 'Only the store''s people can see this' using errcode = '42501';
  end if;
  return query select
    (select count(*)::int from public.parts_orders where shop_id = p_shop and status = 'placed'),
    (select count(*)::int from public.parts_orders where shop_id = p_shop and status = 'confirmed'),
    (select count(*)::int from public.parts_orders where shop_id = p_shop and status = 'ready'),
    (select coalesce(sum(total_kes), 0)::int from public.parts_orders
      where shop_id = p_shop and status = 'collected' and updated_at > now() - interval '7 days'),
    (select coalesce(sum(total_kes), 0)::int from public.parts_orders
      where shop_id = p_shop and status = 'collected' and updated_at > now() - interval '30 days'),
    (select count(*)::int from public.parts_orders
      where shop_id = p_shop and status <> 'cancelled' and created_at > now() - interval '30 days'),
    (select count(distinct provider_id)::int from public.parts_orders
      where shop_id = p_shop and status <> 'cancelled' and created_at > now() - interval '30 days'),
    (select count(*)::int from public.parts_listings where shop_id = p_shop and active and stock_qty <= 2),
    (select count(*)::int from public.parts_listings where shop_id = p_shop and active and stock_qty > 0);
end;
$$;

-- The garages and mechanics who buy from the store, best customers first.
create or replace function public.my_store_customers(p_shop uuid)
returns table (
  provider_id uuid, name text, phone text, area text, orders integer, spent_kes integer,
  last_order_at timestamptz
)
language plpgsql stable security definer set search_path = public
as $$
begin
  if not (public.is_shop_member(p_shop) or public.is_admin()) then
    raise exception 'Only the store''s people can see this' using errcode = '42501';
  end if;
  return query
    select p.id, p.display_name, p.business_phone, p.area,
           count(o.id)::int,
           coalesce(sum(o.total_kes) filter (where o.status = 'collected'), 0)::int,
           max(o.created_at)
      from public.parts_orders o
      join public.providers p on p.id = o.provider_id
     where o.shop_id = p_shop and o.status <> 'cancelled'
     group by p.id
     order by 6 desc, 7 desc;
end;
$$;

-- Ordering, now with pickup or delivery.
drop function public.place_parts_order(uuid, jsonb, text);
create function public.place_parts_order(
  p_provider uuid,
  p_items jsonb,
  p_note text default null,
  p_fulfilment text default 'pickup',
  p_delivery_place text default null
)
returns uuid
language plpgsql security definer set search_path = public
as $$
declare
  v_order uuid;
  v_shop uuid;
  v_total integer := 0;
  v_fee integer := 0;
  it record;
  v_l public.parts_listings;
  s public.parts_shops;
begin
  if not public.is_provider_member(p_provider) then
    raise exception 'Only people at an approved garage or mechanic listing can order parts'
      using errcode = '42501';
  end if;
  if p_items is null or jsonb_typeof(p_items) <> 'array' or jsonb_array_length(p_items) = 0 then
    raise exception 'Add at least one part';
  end if;
  if coalesce(p_fulfilment, 'pickup') not in ('pickup', 'delivery') then
    raise exception 'Choose pickup or delivery';
  end if;
  select min(pl.shop_id::text)::uuid, count(distinct pl.shop_id)
    into v_shop, v_total
    from jsonb_array_elements(p_items) e
    join public.parts_listings pl on pl.id = (e->>'listing_id')::uuid;
  if v_total > 1 then
    raise exception 'One order is for one shop';
  end if;
  if v_shop is null then
    raise exception 'A part in this order is no longer listed';
  end if;
  select * into s from public.parts_shops where id = v_shop;
  if p_fulfilment = 'delivery' then
    if not s.delivers then
      raise exception 'This store does not deliver. Choose pickup';
    end if;
    if length(trim(coalesce(p_delivery_place, ''))) < 3 then
      raise exception 'Say where to deliver';
    end if;
    v_fee := s.delivery_fee_kes;
  end if;
  v_total := 0;

  insert into public.parts_orders (provider_id, shop_id, placed_by, note, total_kes,
                                   fulfilment, delivery_place, delivery_fee_kes)
  values (p_provider, v_shop, auth.uid(), nullif(trim(coalesce(p_note, '')), ''), 0,
          coalesce(p_fulfilment, 'pickup'),
          case when p_fulfilment = 'delivery' then left(trim(p_delivery_place), 200) end, v_fee)
  returning id into v_order;

  for it in
    select (e->>'listing_id')::uuid as listing_id, (e->>'qty')::integer as qty
      from jsonb_array_elements(p_items) e
  loop
    select * into v_l from public.parts_listings where id = it.listing_id for update;
    if v_l.id is null or not v_l.active then
      raise exception 'A part in this order is no longer listed';
    end if;
    if s.status <> 'active' then
      raise exception 'This shop is not taking orders';
    end if;
    if v_l.shop_id <> v_shop then
      raise exception 'One order is for one shop';
    end if;
    if it.qty is null or it.qty < 1 or it.qty > 100 then
      raise exception 'Quantity must be between 1 and 100';
    end if;
    if v_l.stock_qty < it.qty then
      raise exception 'Only % left of %', v_l.stock_qty, v_l.title;
    end if;
    update public.parts_listings set stock_qty = stock_qty - it.qty where id = v_l.id;
    insert into public.parts_order_items (order_id, listing_id, title, unit_price_kes, qty)
    values (v_order, v_l.id, v_l.title, v_l.price_kes, it.qty);
    v_total := v_total + v_l.price_kes * it.qty;
  end loop;

  -- Last, so the shop's text alert sees the full total (sms_alerts trigger).
  update public.parts_orders set total_kes = v_total + v_fee where id = v_order;
  return v_order;
end;
$$;

revoke execute on function public.stores_list(text) from public, anon;
revoke execute on function public.store_by_slug(text) from public, anon;
revoke execute on function public.store_parts(uuid, text, text, text, integer, text, integer, integer) from public, anon;
revoke execute on function public.store_categories(uuid) from public, anon;
revoke execute on function public.update_my_store(uuid, text, text, text, boolean, integer, text) from public, anon;
revoke execute on function public.my_store_summary(uuid) from public, anon;
revoke execute on function public.my_store_customers(uuid) from public, anon;
revoke execute on function public.place_parts_order(uuid, jsonb, text, text, text) from public, anon;
grant execute on function public.stores_list(text) to authenticated;
grant execute on function public.store_by_slug(text) to authenticated;
grant execute on function public.store_parts(uuid, text, text, text, integer, text, integer, integer) to authenticated;
grant execute on function public.store_categories(uuid) to authenticated;
grant execute on function public.update_my_store(uuid, text, text, text, boolean, integer, text) to authenticated;
grant execute on function public.my_store_summary(uuid) to authenticated;
grant execute on function public.my_store_customers(uuid) to authenticated;
grant execute on function public.place_parts_order(uuid, jsonb, text, text, text) to authenticated;
