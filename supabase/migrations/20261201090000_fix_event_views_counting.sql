-- Harden event view counting:
-- 1) Protect views_count from client upserts (parity with jobs.views)
-- 2) Count every authenticated active user once (including admins opening the
--    alumni portal) so QA/admin smoke tests are not silently no-ops
-- 3) Reload PostgREST schema cache

create or replace function public.events_protect_views_count()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  if tg_op = 'UPDATE'
     and coalesce(current_setting('aess.event_views_bump', true), '') <> 'on' then
    new.views_count := old.views_count;
  end if;
  if tg_op = 'INSERT' then
    new.views_count := greatest(coalesce(new.views_count, 0), 0);
  end if;
  return new;
end;
$$;

drop trigger if exists trg_events_protect_views_count on public.events;
create trigger trg_events_protect_views_count
  before insert or update on public.events
  for each row execute function public.events_protect_views_count();

drop function if exists public.increment_event_views(uuid);

create function public.increment_event_views(p_event_id uuid)
returns boolean
language plpgsql
security definer
set search_path = public
as $$
declare
  uid uuid := auth.uid();
  inserted int := 0;
begin
  if uid is null then
    return false;
  end if;
  if not public.caller_is_active() then
    return false;
  end if;
  if p_event_id is null then
    return false;
  end if;

  insert into public.event_viewers (event_id, user_id)
  values (p_event_id, uid)
  on conflict (event_id, user_id) do nothing;
  get diagnostics inserted = row_count;
  if inserted = 0 then
    return false;
  end if;

  perform set_config('aess.event_views_bump', 'on', true);
  update public.events
  set views_count = views_count + 1
  where id = p_event_id;
  perform set_config('aess.event_views_bump', 'off', true);
  return true;
end;
$$;

revoke all on function public.increment_event_views(uuid) from public, anon;
grant execute on function public.increment_event_views(uuid) to authenticated;

notify pgrst, 'reload schema';
