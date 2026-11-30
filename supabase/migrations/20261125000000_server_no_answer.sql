-- Fundi — send on unanswered requests from the server.
--
-- Until now a request nobody answered in 5 minutes was only sent on while the
-- owner's waiting screen was open (it called nudge_my_request). If the owner
-- closed the app or lost signal, the request sat with a silent mechanic.
-- Now the server checks every minute and sends each one on itself, with the
-- same rules: 5 minutes with no answer on the server clock, the next best free
-- mechanic, at most 3 re-sends in all, and the request stays put when nobody
-- else fits. The new mechanic gets the usual text (sms_alerts trigger).
-- The owner's screen still calls nudge_my_request; both use the same function.

-- The shared step. Not callable by anyone through the app.
create or replace function public.hand_on_unanswered(p_request uuid)
returns boolean
language plpgsql security definer set search_path = public
as $$
declare
  r public.service_requests;
  v_next uuid;
begin
  select * into r from public.service_requests
   where id = p_request
   for update skip locked;
  if r.id is null or r.status <> 'requested' or r.provider_id is null
     or r.rematch_count >= 3
     or coalesce(r.assigned_at, r.created_at) > now() - interval '5 minutes' then
    return false;
  end if;

  -- Look for someone else, as if the current mechanic had passed.
  update public.service_requests
     set declined_provider_ids = array_append(declined_provider_ids, r.provider_id)
   where id = p_request;
  v_next := public.next_best_provider(p_request);
  if v_next is null then
    -- Nobody else fits: leave it with the current mechanic.
    update public.service_requests
       set declined_provider_ids = r.declined_provider_ids
     where id = p_request;
    return false;
  end if;

  update public.service_requests
     set provider_id = v_next,
         assigned_at = now(),
         responded_at = null,
         rematch_count = rematch_count + 1,
         handoff = 'no_answer'
   where id = p_request;
  return true;
end;
$$;
revoke execute on function public.hand_on_unanswered(uuid) from public, anon, authenticated;

-- The owner's waiting screen: same as before, through the shared step.
create or replace function public.nudge_my_request(p_request uuid)
returns boolean
language plpgsql security definer set search_path = public
as $$
begin
  if not exists (select 1 from public.service_requests
                  where id = p_request and user_id = auth.uid()) then
    raise exception 'Request not found';
  end if;
  return public.hand_on_unanswered(p_request);
end;
$$;
revoke execute on function public.nudge_my_request(uuid) from public, anon;
grant execute on function public.nudge_my_request(uuid) to authenticated;

-- Every request waiting too long, sent on. Returns how many moved.
-- Only requests from the last 24 hours, the same window the owner sees.
create or replace function public.resend_unanswered_requests()
returns integer
language plpgsql security definer set search_path = public
as $$
declare
  v_id uuid;
  v_moved integer := 0;
begin
  for v_id in
    select r.id from public.service_requests r
     where r.status = 'requested'
       and r.provider_id is not null
       and r.rematch_count < 3
       and coalesce(r.assigned_at, r.created_at) <= now() - interval '5 minutes'
       and r.created_at > now() - interval '24 hours'
     order by r.created_at
     limit 200
  loop
    if public.hand_on_unanswered(v_id) then
      v_moved := v_moved + 1;
    end if;
  end loop;
  return v_moved;
end;
$$;
revoke execute on function public.resend_unanswered_requests() from public, anon, authenticated;

-- Run it every minute with pg_cron where it exists (Supabase has it; the
-- local test database does not, and the tests call the function directly).
do $$
begin
  if exists (select 1 from pg_available_extensions where name = 'pg_cron') then
    create extension if not exists pg_cron;
    perform cron.schedule('fundi-resend-unanswered', '* * * * *',
                          'select public.resend_unanswered_requests()');
  end if;
end $$;
