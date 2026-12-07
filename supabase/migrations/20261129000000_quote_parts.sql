-- Fundi — parts from the stores on a mechanic's quote, ordered for the job.
--
-- Writing a quote, the mechanic can pick a part from a checked store: the
-- line keeps which part it is (quote_lines.listing_id), with the store's
-- price as a starting point the mechanic can change. The owner sees that the
-- part comes from a checked store. Once the owner approves, the mechanic
-- orders those parts for the job: the order keeps which job it is for
-- (parts_orders.request_id).
--
-- Rules (here, not in the app):
--   * a store part on a quote: only on a Part line, only a part the mechanic
--     can buy (listed, its store open);
--   * an order for a job: only for a job this garage or mechanic has taken
--     (accepted or done).

alter table public.quote_lines
  add column listing_id uuid references public.parts_listings (id) on delete set null;

alter table public.parts_orders
  add column request_id uuid references public.service_requests (id) on delete set null;
create index parts_orders_request_idx on public.parts_orders (request_id) where request_id is not null;

-- The mechanic sends a quote. p_lines:
--   [{"kind": "labour", "description": "Replace brake pads", "qty": 1, "unit_price_kes": 1500},
--    {"kind": "part", "description": "Front brake pads", "qty": 1, "unit_price_kes": 3400,
--     "listing_id": "<a store part>"}, ...]
create or replace function public.send_quote(p_request uuid, p_lines jsonb, p_note text default null)
returns uuid
language plpgsql security definer set search_path = public
as $$
declare
  v_provider uuid;
  v_quote uuid;
  v_total integer := 0;
  v_pos integer := 0;
  v_listing uuid;
  l jsonb;
begin
  select r.provider_id into v_provider
    from public.service_requests r
    join public.providers p on p.id = r.provider_id
   where r.id = p_request and r.status = 'accepted'
     and p.owner_user_id = auth.uid() and p.status = 'approved';
  if v_provider is null then
    raise exception 'Only the mechanic who took this request can quote it'
      using errcode = '42501';
  end if;
  if p_lines is null or jsonb_typeof(p_lines) <> 'array'
     or jsonb_array_length(p_lines) = 0 or jsonb_array_length(p_lines) > 20 then
    raise exception 'A quote needs between 1 and 20 lines';
  end if;

  update public.quotes set status = 'withdrawn'
   where request_id = p_request and status = 'sent';

  insert into public.quotes (request_id, provider_id, note, total_kes)
  values (p_request, v_provider, nullif(trim(coalesce(p_note, '')), ''), 0)
  returning id into v_quote;

  for l in select * from jsonb_array_elements(p_lines) loop
    v_pos := v_pos + 1;
    v_listing := nullif(l->>'listing_id', '')::uuid;
    if v_listing is not null then
      if l->>'kind' <> 'part' then
        raise exception 'Only a part line can come from a store';
      end if;
      if not exists (
          select 1 from public.parts_listings pl
            join public.parts_shops s on s.id = pl.shop_id
           where pl.id = v_listing and pl.active and s.status = 'active') then
        raise exception 'That part is no longer in a store';
      end if;
    end if;
    insert into public.quote_lines (quote_id, position, kind, description, qty, unit_price_kes, listing_id)
    values (v_quote, v_pos,
            (l->>'kind')::public.quote_line_kind,
            trim(l->>'description'),
            coalesce((l->>'qty')::integer, 1),
            (l->>'unit_price_kes')::integer,
            v_listing);
    v_total := v_total + coalesce((l->>'qty')::integer, 1) * (l->>'unit_price_kes')::integer;
  end loop;

  update public.quotes set total_kes = v_total where id = v_quote;
  return v_quote;
end;
$$;

-- Ordering, now also for a job.
drop function public.place_parts_order(uuid, jsonb, text, text, text);
create function public.place_parts_order(
  p_provider uuid,
  p_items jsonb,
  p_note text default null,
  p_fulfilment text default 'pickup',
  p_delivery_place text default null,
  p_request uuid default null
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
  if p_request is not null and not exists (
      select 1 from public.service_requests r
       where r.id = p_request and r.provider_id = p_provider and r.status in ('accepted', 'done')) then
    raise exception 'Order parts only for a job you have taken' using errcode = '42501';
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
                                   fulfilment, delivery_place, delivery_fee_kes, request_id)
  values (p_provider, v_shop, auth.uid(), nullif(trim(coalesce(p_note, '')), ''), 0,
          coalesce(p_fulfilment, 'pickup'),
          case when p_fulfilment = 'delivery' then left(trim(p_delivery_place), 200) end, v_fee,
          p_request)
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
revoke execute on function public.place_parts_order(uuid, jsonb, text, text, text, uuid) from public, anon;
grant execute on function public.place_parts_order(uuid, jsonb, text, text, text, uuid) to authenticated;
