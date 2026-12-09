-- Fundi — personal demo links.
--
-- An admin makes a pass for one person: a name, an end date and time. The
-- link is <site>/demo/<code>. The first phone or computer that opens it
-- keeps it; any other device is told the link is in use elsewhere. The demo
-- itself runs on sample data inside the browser, so a pass gives no access
-- to real data: this table only says whether the link still works.
--
-- Rules (here, not in the app):
--   * only admins make, list, free or end passes, and each step is logged;
--   * anyone holding the code can open it, from one device, until it ends;
--   * a pass ends at most a year after it is made.

create table public.demo_passes (
  id uuid primary key default gen_random_uuid(),
  code text not null unique,
  name text not null check (char_length(name) between 2 and 60),
  expires_at timestamptz not null,
  device_id text,
  claimed_at timestamptz,
  last_opened_at timestamptz,
  opens integer not null default 0,
  revoked boolean not null default false,
  created_by uuid,
  created_at timestamptz not null default now()
);
alter table public.demo_passes enable row level security;
revoke all on public.demo_passes from public, anon, authenticated;

-- A 12 letter code that cannot be guessed: letters and digits.
create or replace function public._demo_code() returns text
language plpgsql volatile set search_path = public
as $$
declare
  v_chars constant text := 'ABCDEFGHJKLMNPQRSTUVWXYZabcdefghijkmnopqrstuvwxyz23456789';
  v_bytes bytea := uuid_send(gen_random_uuid()) || uuid_send(gen_random_uuid());
  v_code text := '';
begin
  for i in 0..11 loop
    v_code := v_code || substr(v_chars, 1 + get_byte(v_bytes, i) % char_length(v_chars), 1);
  end loop;
  return v_code;
end;
$$;
revoke execute on function public._demo_code() from public, anon, authenticated;

-- Opening a link. Returns the status (ok, expired, other_device, ended,
-- unknown), and for a pass that exists, the name and end time.
create or replace function public.open_demo_pass(p_code text, p_device text)
returns jsonb
language plpgsql volatile security definer set search_path = public
as $$
declare
  p public.demo_passes;
  v_status text;
begin
  if p_device is null or char_length(p_device) not between 8 and 100 then
    raise exception 'This device could not be identified' using errcode = '22023';
  end if;
  select * into p from public.demo_passes
   where code = p_code and char_length(coalesce(p_code, '')) between 6 and 40
   for update;
  if not found then
    return jsonb_build_object('status', 'unknown');
  end if;
  if p.revoked then
    v_status := 'ended';
  elsif p.expires_at <= now() then
    v_status := 'expired';
  elsif p.device_id is null then
    update public.demo_passes
       set device_id = p_device, claimed_at = now(), last_opened_at = now(), opens = opens + 1
     where id = p.id;
    v_status := 'ok';
  elsif p.device_id = p_device then
    update public.demo_passes set last_opened_at = now(), opens = opens + 1 where id = p.id;
    v_status := 'ok';
  else
    v_status := 'other_device';
  end if;
  return jsonb_build_object('status', v_status, 'name', p.name, 'expires_at', p.expires_at);
end;
$$;
revoke execute on function public.open_demo_pass(text, text) from public;
grant execute on function public.open_demo_pass(text, text) to anon, authenticated;

create or replace function public.admin_create_demo_pass(p_name text, p_expires_at timestamptz)
returns text
language plpgsql volatile security definer set search_path = public
as $$
declare
  v_name text := btrim(coalesce(p_name, ''));
  v_code text;
  v_id uuid;
begin
  if not public.is_admin() then
    raise exception 'Admins only' using errcode = '42501';
  end if;
  if char_length(v_name) not between 2 and 60 then
    raise exception 'Write a name of 2 to 60 letters' using errcode = '22023';
  end if;
  if p_expires_at is null or p_expires_at <= now() + interval '10 minutes' then
    raise exception 'Pick an end time later than now' using errcode = '22023';
  end if;
  if p_expires_at > now() + interval '1 year' then
    raise exception 'A demo can last up to a year' using errcode = '22023';
  end if;
  loop
    v_code := public._demo_code();
    exit when not exists (select 1 from public.demo_passes where code = v_code);
  end loop;
  insert into public.demo_passes (code, name, expires_at, created_by)
  values (v_code, v_name, p_expires_at, auth.uid())
  returning id into v_id;
  perform public._audit('demo.added', 'demo', v_id, v_name, null,
    to_char(p_expires_at at time zone 'Africa/Nairobi', 'DD Mon YYYY HH24:MI'));
  return v_code;
end;
$$;
revoke execute on function public.admin_create_demo_pass(text, timestamptz) from public, anon;
grant execute on function public.admin_create_demo_pass(text, timestamptz) to authenticated;

create or replace function public.admin_demo_passes()
returns table (
  code text, name text, expires_at timestamptz, claimed_at timestamptz,
  last_opened_at timestamptz, opens integer, revoked boolean, created_at timestamptz
)
language plpgsql stable security definer set search_path = public
as $$
begin
  if not public.is_admin() then
    raise exception 'Admins only' using errcode = '42501';
  end if;
  return query
    select d.code, d.name, d.expires_at, d.claimed_at, d.last_opened_at, d.opens,
           d.revoked, d.created_at
      from public.demo_passes d
     order by d.created_at desc
     limit 200;
end;
$$;
revoke execute on function public.admin_demo_passes() from public, anon;
grant execute on function public.admin_demo_passes() to authenticated;

-- Let the link be opened on a new device (lost phone, new laptop).
create or replace function public.admin_free_demo_device(p_code text)
returns void
language plpgsql volatile security definer set search_path = public
as $$
declare
  p public.demo_passes;
begin
  if not public.is_admin() then
    raise exception 'Admins only' using errcode = '42501';
  end if;
  update public.demo_passes set device_id = null, claimed_at = null
   where code = p_code returning * into p;
  if not found then
    raise exception 'No such demo link' using errcode = 'P0002';
  end if;
  perform public._audit('demo.device', 'demo', p.id, p.name, null, 'freed');
end;
$$;
revoke execute on function public.admin_free_demo_device(text) from public, anon;
grant execute on function public.admin_free_demo_device(text) to authenticated;

create or replace function public.admin_end_demo_pass(p_code text)
returns void
language plpgsql volatile security definer set search_path = public
as $$
declare
  p public.demo_passes;
begin
  if not public.is_admin() then
    raise exception 'Admins only' using errcode = '42501';
  end if;
  update public.demo_passes set revoked = true
   where code = p_code and not revoked returning * into p;
  if not found then
    raise exception 'No such demo link, or it has ended' using errcode = 'P0002';
  end if;
  perform public._audit('demo.ended', 'demo', p.id, p.name, null, 'ended');
end;
$$;
revoke execute on function public.admin_end_demo_pass(text) from public, anon;
grant execute on function public.admin_end_demo_pass(text) to authenticated;
