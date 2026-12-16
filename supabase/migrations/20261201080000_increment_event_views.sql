-- Unique viewers for events (parity with jobs / forum topics):
-- - Count at most once per authenticated non-admin user per event
-- - Admins never increment view counters
-- - SECURITY DEFINER RPC so alumni can bump views despite admin-only events UPDATE RLS

create table if not exists public.event_viewers (
  event_id uuid not null references public.events (id) on delete cascade,
  user_id uuid not null references auth.users (id) on delete cascade,
  viewed_at timestamptz not null default now(),
  primary key (event_id, user_id)
);

create index if not exists event_viewers_user_id_idx on public.event_viewers (user_id);

alter table public.event_viewers enable row level security;

-- No direct client DML; RPC is security definer.
revoke all on table public.event_viewers from anon, authenticated;
grant select on table public.event_viewers to authenticated;

drop policy if exists event_viewers_select_own on public.event_viewers;
create policy event_viewers_select_own
  on public.event_viewers for select to authenticated
  using (
    (select public.is_admin())
    or user_id = (select auth.uid())
  );

create or replace function public.increment_event_views(p_event_id uuid)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  uid uuid := auth.uid();
  inserted int := 0;
begin
  if uid is null then
    return;
  end if;
  if not public.caller_is_active() then
    return;
  end if;
  -- Admins manage the catalog; their opens are not alumni engagement.
  if public.is_admin() then
    return;
  end if;
  if p_event_id is null then
    return;
  end if;

  insert into public.event_viewers (event_id, user_id)
  values (p_event_id, uid)
  on conflict (event_id, user_id) do nothing;
  get diagnostics inserted = row_count;
  if inserted = 0 then
    return;
  end if;

  update public.events
  set views_count = views_count + 1
  where id = p_event_id;
end;
$$;

revoke all on function public.increment_event_views(uuid) from public, anon;
grant execute on function public.increment_event_views(uuid) to authenticated;
