-- How often owners reach each mechanic from the app: call and WhatsApp taps,
-- and "yes, they helped", over the last few days (Nairobi time). Admins only.
create or replace function public.admin_contacts(p_days integer default 7)
returns table (
  provider_id uuid,
  name text,
  area text,
  calls integer,
  whatsapp integer,
  helped integer
)
language plpgsql stable security definer set search_path = public
as $$
declare
  v_days integer := least(greatest(coalesce(p_days, 7), 1), 90);
  v_from timestamptz :=
    (((now() at time zone 'Africa/Nairobi')::date - (v_days - 1))::timestamp)
      at time zone 'Africa/Nairobi';
begin
  if not public.is_admin() then
    raise exception 'Admins only' using errcode = '42501';
  end if;
  return query
    select p.id, p.display_name, p.area,
           count(*) filter (where e.kind = 'call_tap')::int,
           count(*) filter (where e.kind = 'whatsapp_tap')::int,
           count(*) filter (where e.kind = 'call_helped')::int
      from public.contact_events e
      join public.providers p on p.id = e.provider_id
     where e.created_at >= v_from
       and e.kind in ('call_tap', 'whatsapp_tap', 'call_helped')
     group by p.id, p.display_name, p.area
     order by 4 + 5 desc, 2;
end;
$$;
revoke execute on function public.admin_contacts(integer) from public, anon;
grant execute on function public.admin_contacts(integer) to authenticated;
