-- Fundi — the admin's directory of mechanics and garages, built for thousands.
--
-- Until now the console loaded every listing, with its checks and documents,
-- each time a screen opened. That is fine for ten and slow for a thousand.
-- admin_directory() returns one page at a time, already filtered, searched
-- and sorted on the server, with the total and the count per status for the
-- tabs. A garage's size (people who can sign in, mobile mechanics who work
-- with it) comes with each row, so the list can show it.
--
-- A mobile mechanic can work with a garage: providers.garage_id (there since
-- the first migration, unused until now). admin_link_garage() sets it.
--
-- Rules (here, not in the app):
--   * admins only, for both; anyone else gets an error;
--   * only a mobile mechanic can be linked, only to a garage, never to itself.

create index if not exists providers_garage_idx on public.providers (garage_id) where garage_id is not null;
create index if not exists providers_created_idx on public.providers (created_at desc);

create or replace function public.admin_directory(
  p_status public.provider_status default null,   -- null: every status
  p_type public.provider_type default null,       -- null: garages and mobile
  p_area text default null,                       -- exact area name
  p_search text default null,                     -- name, area, any phone or person's name
  p_missing_id boolean default false,             -- only those without a passed ID check
  p_garage uuid default null,                     -- only mobile mechanics working with this garage
  p_sort text default 'newest',                   -- newest | oldest | name | rating
  p_limit integer default 50,
  p_offset integer default 0
)
returns table (
  id uuid,
  type public.provider_type,
  display_name text,
  business_phone text,
  area text,
  status public.provider_status,
  created_at timestamptz,
  checks_passed integer,
  checks_needed integer,
  identity_passed boolean,
  garage_id uuid,
  garage_name text,
  people integer,
  linked_mechanics integer,
  availability text,
  rating_avg numeric,
  rating_count integer,
  jobs_done integer,
  total_count bigint
)
language plpgsql stable security definer set search_path = public
as $$
declare
  v_q text := nullif(lower(trim(coalesce(p_search, ''))), '');
  v_digits text := nullif(regexp_replace(coalesce(p_search, ''), '\D', '', 'g'), '');
begin
  if not public.is_admin() then
    raise exception 'Admins only' using errcode = '42501';
  end if;
  -- 0712… and +254712… are the same number; fewer than 4 digits is not a number.
  if v_digits is not null then
    v_digits := regexp_replace(regexp_replace(v_digits, '^254', ''), '^0', '');
    if length(v_digits) < 4 then v_digits := null; end if;
  end if;

  return query
  with base as (
    select p.*,
           (select count(*)::int from public.verification_checks v
             where v.provider_id = p.id and v.status = 'passed'
               and (v.expires_at is null or v.expires_at > now())) as passed,
           exists (select 1 from public.verification_checks v
                    where v.provider_id = p.id and v.kind = 'identity' and v.status = 'passed'
                      and (v.expires_at is null or v.expires_at > now())) as id_ok
      from public.providers p
     where (p_status is null or p.status = p_status)
       and (p_type is null or p.type = p_type)
       and (p_area is null or p.area = p_area)
       and (p_garage is null or p.garage_id = p_garage)
       and (v_q is null and v_digits is null
            or (v_q is not null and (lower(p.display_name) like '%' || v_q || '%'
                                     or lower(p.area) like '%' || v_q || '%'))
            or (v_digits is not null and regexp_replace(p.business_phone, '\D', '', 'g') like '%' || v_digits || '%')
            or exists (select 1 from public.memberships m
                        where m.provider_id = p.id
                          and ((v_digits is not null and m.phone like '%' || v_digits || '%')
                               or (v_q is not null and lower(coalesce(m.full_name, '')) like '%' || v_q || '%'))))
  )
  select b.id, b.type, b.display_name, b.business_phone, b.area, b.status, b.created_at,
         least(b.passed, case when b.type = 'garage' then 4 else 3 end),
         case when b.type = 'garage' then 4 else 3 end,
         b.id_ok,
         b.garage_id, g.display_name,
         (select count(*)::int from public.memberships m where m.provider_id = b.id and m.active),
         (select count(*)::int from public.providers x where x.garage_id = b.id),
         case
           when a.status = 'available' and a.expires_at > now() then 'available'
           when a.status = 'available' then 'unconfirmed'
           when a.status = 'busy' then 'busy'
           else 'offline'
         end,
         b.rating_avg, b.rating_count,
         (select count(*)::int from public.service_requests r
           where r.provider_id = b.id and r.status = 'done'),
         count(*) over ()
    from base b
    left join public.providers g on g.id = b.garage_id
    left join public.availability a on a.provider_id = b.id
   where not p_missing_id or not b.id_ok
   order by
     case when p_sort = 'name' then lower(b.display_name) end asc,
     case when p_sort = 'rating' then b.rating_avg end desc nulls last,
     case when p_sort = 'oldest' then b.created_at end asc,
     b.created_at desc,
     b.id
   limit least(greatest(coalesce(p_limit, 50), 1), 200)
  offset greatest(coalesce(p_offset, 0), 0);
end;
$$;
revoke execute on function public.admin_directory(public.provider_status, public.provider_type, text, text, boolean, uuid, text, integer, integer) from public, anon;
grant execute on function public.admin_directory(public.provider_status, public.provider_type, text, text, boolean, uuid, text, integer, integer) to authenticated;

-- How many in each status, for the tabs. Same filters as the list.
create or replace function public.admin_directory_counts(
  p_type public.provider_type default null,
  p_area text default null,
  p_search text default null
)
returns table (status public.provider_status, n bigint)
language plpgsql stable security definer set search_path = public
as $$
begin
  if not public.is_admin() then
    raise exception 'Admins only' using errcode = '42501';
  end if;
  return query
    select s.status, coalesce(max(d.total_count), 0)
      from unnest(enum_range(null::public.provider_status)) s(status)
      left join lateral public.admin_directory(s.status, p_type, p_area, p_search, false, null, 'newest', 1, 0) d on true
     group by s.status;
end;
$$;
revoke execute on function public.admin_directory_counts(public.provider_type, text, text) from public, anon;
grant execute on function public.admin_directory_counts(public.provider_type, text, text) to authenticated;

-- A mobile mechanic works with a garage, or (null) on their own.
create or replace function public.admin_link_garage(p_mechanic uuid, p_garage uuid)
returns void
language plpgsql security definer set search_path = public
as $$
begin
  if not public.is_admin() then
    raise exception 'Admins only' using errcode = '42501';
  end if;
  if not exists (select 1 from public.providers where id = p_mechanic and type = 'mobile_mechanic') then
    raise exception 'Only a mobile mechanic can work with a garage';
  end if;
  if p_garage is not null and not exists (select 1 from public.providers where id = p_garage and type = 'garage') then
    raise exception 'Pick a garage';
  end if;
  update public.providers set garage_id = p_garage where id = p_mechanic;
end;
$$;
revoke execute on function public.admin_link_garage(uuid, uuid) from public, anon;
grant execute on function public.admin_link_garage(uuid, uuid) to authenticated;

-- Nobody but these functions changes garage_id from the app.
create or replace function public.guard_garage_link()
returns trigger
language plpgsql security definer set search_path = public
as $$
begin
  if new.garage_id is not null then
    if new.garage_id = new.id then
      raise exception 'A listing cannot work with itself';
    end if;
    if new.type <> 'mobile_mechanic'
       or not exists (select 1 from public.providers g where g.id = new.garage_id and g.type = 'garage') then
      raise exception 'Only a mobile mechanic can work with a garage';
    end if;
  end if;
  return new;
end;
$$;
revoke execute on function public.guard_garage_link() from public, anon, authenticated;
drop trigger if exists providers_garage_link on public.providers;
create trigger providers_garage_link
  before insert or update of garage_id, type on public.providers
  for each row execute function public.guard_garage_link();
