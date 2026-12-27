-- Counter staff at a parts shop work the orders and the stock. The store's
-- sales totals and its list of customers are for the owner (and the Fundi
-- team) only. The order cards themselves, with their totals, stay visible to
-- staff: they take the money when a buyer collects.

create or replace function public.is_shop_owner(p_shop uuid)
returns boolean
language sql stable security definer set search_path = public
as $$
  select exists (
    select 1 from public.memberships m
      join public.parts_shops s on s.id = m.shop_id
     where m.shop_id = p_shop and m.user_id = auth.uid()
       and m.active and m.role = 'owner' and s.status = 'active');
$$;
revoke execute on function public.is_shop_owner(uuid) from public, anon;
grant execute on function public.is_shop_owner(uuid) to authenticated;

-- The numbers on the store's home. Staff get the work counts (new, to get
-- ready, waiting for pickup, stock); the money and buyer counts are null.
create or replace function public.my_store_summary(p_shop uuid)
returns table (
  new_orders integer, to_prepare integer, waiting_pickup integer, sales_7d_kes integer,
  sales_30d_kes integer, orders_30d integer, customers_30d integer, low_stock integer,
  parts_live integer
)
language plpgsql stable security definer set search_path = public
as $$
declare
  v_owner boolean := public.is_admin() or public.is_shop_owner(p_shop);
begin
  if not (v_owner or public.is_shop_member(p_shop)) then
    raise exception 'Only the store''s people can see this' using errcode = '42501';
  end if;
  return query select
    (select count(*)::int from public.parts_orders where shop_id = p_shop and status = 'placed'),
    (select count(*)::int from public.parts_orders where shop_id = p_shop and status = 'confirmed'),
    (select count(*)::int from public.parts_orders where shop_id = p_shop and status = 'ready'),
    case when v_owner then (select coalesce(sum(total_kes), 0)::int from public.parts_orders
      where shop_id = p_shop and status = 'collected' and updated_at > now() - interval '7 days') end,
    case when v_owner then (select coalesce(sum(total_kes), 0)::int from public.parts_orders
      where shop_id = p_shop and status = 'collected' and updated_at > now() - interval '30 days') end,
    case when v_owner then (select count(*)::int from public.parts_orders
      where shop_id = p_shop and status <> 'cancelled' and created_at > now() - interval '30 days') end,
    case when v_owner then (select count(distinct provider_id)::int from public.parts_orders
      where shop_id = p_shop and status <> 'cancelled' and created_at > now() - interval '30 days') end,
    (select count(*)::int from public.parts_listings where shop_id = p_shop and active and stock_qty <= 2),
    (select count(*)::int from public.parts_listings where shop_id = p_shop and active and stock_qty > 0);
end;
$$;

-- The garages and mechanics who buy from the store: the owner's page only.
create or replace function public.my_store_customers(p_shop uuid)
returns table (
  provider_id uuid, name text, phone text, area text, orders integer, spent_kes integer,
  last_order_at timestamptz
)
language plpgsql stable security definer set search_path = public
as $$
begin
  if not (public.is_admin() or public.is_shop_owner(p_shop)) then
    raise exception 'Only the store''s owner can see its customers' using errcode = '42501';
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
