-- Unique viewers for jobs and forum topics:
-- - Count at most once per authenticated non-admin user per item
-- - Admins never increment view counters

create table if not exists public.job_viewers (
  job_id uuid not null references public.jobs (id) on delete cascade,
  user_id uuid not null references auth.users (id) on delete cascade,
  viewed_at timestamptz not null default now(),
  primary key (job_id, user_id)
);

create index if not exists job_viewers_user_id_idx on public.job_viewers (user_id);

create table if not exists public.forum_topic_viewers (
  topic_id uuid not null references public.forum_topics (id) on delete cascade,
  user_id uuid not null references auth.users (id) on delete cascade,
  viewed_at timestamptz not null default now(),
  primary key (topic_id, user_id)
);

create index if not exists forum_topic_viewers_user_id_idx
  on public.forum_topic_viewers (user_id);

alter table public.job_viewers enable row level security;
alter table public.forum_topic_viewers enable row level security;

-- No direct client DML; RPCs are security definer.
revoke all on table public.job_viewers from anon, authenticated;
revoke all on table public.forum_topic_viewers from anon, authenticated;
grant select on table public.job_viewers to authenticated;
grant select on table public.forum_topic_viewers to authenticated;

drop policy if exists job_viewers_select_own on public.job_viewers;
create policy job_viewers_select_own
  on public.job_viewers for select to authenticated
  using (
    (select public.is_admin())
    or user_id = (select auth.uid())
  );

drop policy if exists forum_topic_viewers_select_own on public.forum_topic_viewers;
create policy forum_topic_viewers_select_own
  on public.forum_topic_viewers for select to authenticated
  using (
    (select public.is_admin())
    or user_id = (select auth.uid())
  );

create or replace function public.increment_job_views(p_job_id uuid)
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
  if p_job_id is null then
    return;
  end if;

  insert into public.job_viewers (job_id, user_id)
  values (p_job_id, uid)
  on conflict (job_id, user_id) do nothing;
  get diagnostics inserted = row_count;
  if inserted = 0 then
    return;
  end if;

  perform set_config('aess.job_views_bump', 'on', true);
  update public.jobs
  set views = views + 1
  where id = p_job_id;
  perform set_config('aess.job_views_bump', 'off', true);
end;
$$;

create or replace function public.increment_forum_topic_views(p_topic_id uuid)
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
  if public.is_admin() then
    return;
  end if;
  if p_topic_id is null then
    return;
  end if;

  insert into public.forum_topic_viewers (topic_id, user_id)
  values (p_topic_id, uid)
  on conflict (topic_id, user_id) do nothing;
  get diagnostics inserted = row_count;
  if inserted = 0 then
    return;
  end if;

  update public.forum_topics
  set view_count = view_count + 1
  where id = p_topic_id;
end;
$$;

revoke all on function public.increment_job_views(uuid) from public, anon;
grant execute on function public.increment_job_views(uuid) to authenticated;

revoke all on function public.increment_forum_topic_views(uuid) from public, anon;
grant execute on function public.increment_forum_topic_views(uuid) to authenticated;
