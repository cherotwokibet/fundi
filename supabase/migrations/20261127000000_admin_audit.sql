-- Fundi — an audit log of every admin action, and requests per day.
--
-- Who did what, to which listing, shop, person or complaint, from what to
-- what, and why. Written by triggers on the tables themselves, so no screen
-- and no function can change something without it being logged. Nobody can
-- write or change the log; admins read it through admin_activity().
--
-- Pausing a listing now needs a reason (admin_set_status's new p_reason),
-- which the log keeps. requests_by_day feeds the overview's chart.
--
-- Rules (here, not in the app):
--   * every row is written by a trigger; nobody inserts, edits or deletes;
--   * admins only read it;
--   * pausing a listing needs a reason of at least 3 characters.

create table public.admin_audit (
  id bigint generated always as identity primary key,
  at timestamptz not null default now(),
  actor uuid,                 -- auth.uid(); null for the server's own jobs
  action text not null,       -- listing.added, listing.status, check.identity, ...
  target_kind text not null,  -- listing | shop | person | complaint
  target_id uuid,
  target_name text,
  from_value text,
  to_value text,
  reason text
);
create index admin_audit_at_idx on public.admin_audit (at desc);
create index admin_audit_target_idx on public.admin_audit (target_id, at desc);
alter table public.admin_audit enable row level security;
revoke all on public.admin_audit from public, anon, authenticated;

-- One line in the log. The reason, if any, comes from the current
-- transaction (set by admin_set_status).
create or replace function public._audit(
  p_action text, p_kind text, p_id uuid, p_name text, p_from text, p_to text
) returns void
language sql security definer set search_path = public
as $$
  insert into public.admin_audit (actor, action, target_kind, target_id, target_name, from_value, to_value, reason)
  values (auth.uid(), p_action, p_kind, p_id, p_name, p_from, p_to,
          nullif(current_setting('fundi.reason', true), ''));
$$;
revoke execute on function public._audit(text, text, uuid, text, text, text) from public, anon, authenticated;

create or replace function public.audit_providers() returns trigger
language plpgsql security definer set search_path = public
as $$
begin
  if tg_op = 'INSERT' then
    perform public._audit('listing.added', 'listing', new.id, new.display_name, null, new.type::text);
    return new;
  end if;
  if new.status is distinct from old.status then
    perform public._audit('listing.status', 'listing', new.id, new.display_name, old.status::text, new.status::text);
  end if;
  if new.garage_id is distinct from old.garage_id then
    perform public._audit('listing.garage', 'listing', new.id, new.display_name,
      (select display_name from public.providers where id = old.garage_id),
      (select display_name from public.providers where id = new.garage_id));
  end if;
  return new;
end;
$$;
create trigger providers_audit after insert or update of status, garage_id on public.providers
  for each row execute function public.audit_providers();

create or replace function public.audit_checks() returns trigger
language plpgsql security definer set search_path = public
as $$
begin
  if tg_op = 'UPDATE' and new.status is not distinct from old.status then
    return new;
  end if;
  perform public._audit('check.' || new.kind::text, 'listing', new.provider_id,
    (select display_name from public.providers where id = new.provider_id),
    case when tg_op = 'UPDATE' then old.status::text end, new.status::text);
  return new;
end;
$$;
create trigger verification_checks_audit after insert or update of status on public.verification_checks
  for each row execute function public.audit_checks();

create or replace function public.audit_documents() returns trigger
language plpgsql security definer set search_path = public
as $$
begin
  perform public._audit('document.added', 'listing', new.provider_id,
    (select display_name from public.providers where id = new.provider_id), null, new.kind::text);
  return new;
end;
$$;
create trigger provider_documents_audit after insert or update of storage_path on public.provider_documents
  for each row execute function public.audit_documents();

create or replace function public.audit_members() returns trigger
language plpgsql security definer set search_path = public
as $$
declare
  v_name text := coalesce(
    (select display_name from public.providers where id = new.provider_id),
    (select name from public.parts_shops where id = new.shop_id));
  v_who text := coalesce(new.full_name, '+' || new.phone);
begin
  if tg_op = 'INSERT' then
    perform public._audit('person.added', 'person', coalesce(new.provider_id, new.shop_id), v_name, null, v_who);
  elsif new.active is distinct from old.active then
    perform public._audit(case when new.active then 'person.on' else 'person.off' end, 'person',
      coalesce(new.provider_id, new.shop_id), v_name, null, v_who);
  end if;
  return new;
end;
$$;
create trigger memberships_audit after insert or update of active on public.memberships
  for each row execute function public.audit_members();

create or replace function public.audit_shops() returns trigger
language plpgsql security definer set search_path = public
as $$
begin
  if tg_op = 'INSERT' then
    perform public._audit('shop.added', 'shop', new.id, new.name, null, null);
  elsif new.status is distinct from old.status then
    perform public._audit('shop.status', 'shop', new.id, new.name, old.status::text, new.status::text);
  end if;
  return new;
end;
$$;
create trigger parts_shops_audit after insert or update of status on public.parts_shops
  for each row execute function public.audit_shops();

create or replace function public.audit_complaints() returns trigger
language plpgsql security definer set search_path = public
as $$
declare
  v_name text := (select display_name from public.providers where id = new.provider_id);
begin
  if new.status is distinct from old.status then
    perform public._audit('complaint.decided', 'complaint', new.id, v_name, old.status::text,
      new.status::text || case when new.refund_kes > 0 then ' · refund KES ' || new.refund_kes else '' end);
  end if;
  if new.refund_status is distinct from old.refund_status and new.refund_status = 'paid' then
    perform public._audit('refund.paid', 'complaint', new.id, v_name, 'due',
      'paid · ' || coalesce(new.refund_reference, ''));
  end if;
  return new;
end;
$$;
create trigger complaints_audit after update of status, refund_status on public.complaints
  for each row execute function public.audit_complaints();

revoke execute on function public.audit_providers(), public.audit_checks(), public.audit_documents(),
  public.audit_members(), public.audit_shops(), public.audit_complaints() from public, anon, authenticated;

-- Approve or pause, now with a reason. Pausing needs one; it goes in the log.
drop function public.admin_set_status(uuid, public.provider_status);
create function public.admin_set_status(
  p_provider uuid,
  p_status public.provider_status,
  p_reason text default null
)
returns void
language plpgsql security definer set search_path = public
as $$
begin
  if not public.is_admin() then
    raise exception 'Admins only';
  end if;
  if p_status = 'suspended' and length(trim(coalesce(p_reason, ''))) < 3 then
    raise exception 'Say why you are pausing this listing';
  end if;
  -- Nobody goes live without a passed identity check.
  if p_status = 'approved' and not exists (
       select 1 from public.verification_checks v
        where v.provider_id = p_provider and v.kind = 'identity' and v.status = 'passed') then
    raise exception 'Pass the identity check before approving';
  end if;
  perform set_config('fundi.reason', left(trim(coalesce(p_reason, '')), 300), true);
  update public.providers set status = p_status where id = p_provider;
  if not found then
    raise exception 'Provider not found';
  end if;
  perform set_config('fundi.reason', '', true);
end;
$$;
revoke execute on function public.admin_set_status(uuid, public.provider_status, text) from public, anon;
grant execute on function public.admin_set_status(uuid, public.provider_status, text) to authenticated;

-- The log, newest first, a page at a time. p_kind: listing | shop | person |
-- complaint; p_target: one listing, shop or complaint.
create or replace function public.admin_activity(
  p_kind text default null,
  p_target uuid default null,
  p_limit integer default 50,
  p_offset integer default 0
)
returns table (
  id bigint,
  at timestamptz,
  actor_phone text,
  action text,
  target_kind text,
  target_id uuid,
  target_name text,
  from_value text,
  to_value text,
  reason text,
  total_count bigint
)
language plpgsql stable security definer set search_path = public
as $$
begin
  if not public.is_admin() then
    raise exception 'Admins only' using errcode = '42501';
  end if;
  return query
    select a.id, a.at, u.phone, a.action, a.target_kind, a.target_id, a.target_name,
           a.from_value, a.to_value, a.reason, count(*) over ()
      from public.admin_audit a
      left join auth.users u on u.id = a.actor
     where (p_kind is null or a.target_kind = p_kind)
       and (p_target is null or a.target_id = p_target)
     order by a.at desc, a.id desc
     limit least(greatest(coalesce(p_limit, 50), 1), 200)
    offset greatest(coalesce(p_offset, 0), 0);
end;
$$;
revoke execute on function public.admin_activity(text, uuid, integer, integer) from public, anon;
grant execute on function public.admin_activity(text, uuid, integer, integer) to authenticated;

-- Requests sent and taken each day, Nairobi time, for the last p_days days
-- (oldest first, today last, days with none included).
create or replace function public.admin_requests_by_day(p_days integer default 14)
returns table (day date, sent integer, taken integer)
language plpgsql stable security definer set search_path = public
as $$
declare
  v_days integer := least(greatest(coalesce(p_days, 14), 1), 90);
  v_today date := (now() at time zone 'Africa/Nairobi')::date;
begin
  if not public.is_admin() then
    raise exception 'Admins only' using errcode = '42501';
  end if;
  return query
    select d::date,
           (select count(*)::int from public.service_requests r
             where (r.created_at at time zone 'Africa/Nairobi')::date = d::date),
           (select count(*)::int from public.service_requests r
             where r.responded_at is not null and r.status in ('accepted', 'done')
               and (r.created_at at time zone 'Africa/Nairobi')::date = d::date)
      from generate_series(v_today - (v_days - 1), v_today, interval '1 day') d
     order by 1;
end;
$$;
revoke execute on function public.admin_requests_by_day(integer) from public, anon;
grant execute on function public.admin_requests_by_day(integer) to authenticated;
