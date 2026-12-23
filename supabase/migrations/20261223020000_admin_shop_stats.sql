-- Each parts shop's last few days for the admin's Parts shops list: orders
-- (not cancelled), sales collected or delivered, buyers, orders still open,
-- and when the last order came in. Every shop is listed, with zeros if quiet.
-- Admins only.
create or replace function public.admin_shop_stats(p_days integer default 30)
returns table (
  shop_id uuid,
  orders integer,
  sales_kes integer,
  buyers integer,
  open_orders integer,
  last_order_at timestamptz
)
language plpgsql stable security definer set search_path = public
as $$
declare
  v_from timestamptz := now() - make_interval(days => least(greatest(coalesce(p_days, 30), 1), 365));
begin
  if not public.is_admin() then
    raise exception 'Admins only' using errcode = '42501';
  end if;
  return query
    select s.id,
           count(o.id) filter (where o.created_at >= v_from and o.status <> 'cancelled')::int,
           coalesce(sum(o.total_kes) filter (where o.created_at >= v_from and o.status = 'collected'), 0)::int,
           count(distinct o.provider_id) filter (where o.created_at >= v_from and o.status <> 'cancelled')::int,
           count(o.id) filter (where o.status in ('placed', 'confirmed', 'ready'))::int,
           max(o.created_at) filter (where o.status <> 'cancelled')
      from public.parts_shops s
      left join public.parts_orders o on o.shop_id = s.id
     group by s.id;
end;
$$;
revoke execute on function public.admin_shop_stats(integer) from public, anon;
grant execute on function public.admin_shop_stats(integer) to authenticated;
