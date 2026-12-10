-- Search now says which aisle each part is in, so the app can show the aisle,
-- filter by it and pick a stand-in photo. Without it every part read "Other".
-- The return type changes, so the function is dropped and made again.
drop function if exists public.search_parts(text, text, integer);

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
  distance_km double precision,
  category text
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
                else round((st_distance(s.location, v_here) / 1000.0)::numeric, 1)::double precision end,
           l.category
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

revoke execute on function public.search_parts(text, text, integer) from public, anon;
grant execute on function public.search_parts(text, text, integer) to authenticated;
