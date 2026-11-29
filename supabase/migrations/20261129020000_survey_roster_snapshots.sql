-- Wave-scoped List Builder: freeze who was on the roster (and registered)
-- at first publish. Re-publish / late assign must not overwrite rows.

begin;

-- ---------------------------------------------------------------------------
-- 1. Optional registration timestamp (synced by trigger on link / unlink)
-- ---------------------------------------------------------------------------
alter table public.alumni_members
  add column if not exists registered_at timestamptz;

comment on column public.alumni_members.registered_at is
  'When the portal account was linked. Cleared on admin remove / unlink.';

update public.alumni_members m
set registered_at = coalesce(m.registered_at, m.updated_at, m.created_at)
where m.is_registered_user
  and m.auth_uid is not null
  and m.registered_at is null;

create or replace function public.alumni_members_registered_at_sync()
returns trigger
language plpgsql
set search_path = public
as $$
begin
  if new.is_registered_user
     and (tg_op = 'INSERT' or old.is_registered_user is distinct from true) then
    new.registered_at := coalesce(new.registered_at, now());
  elsif not new.is_registered_user then
    new.registered_at := null;
  end if;
  return new;
end;
$$;

drop trigger if exists trg_alumni_members_registered_at
  on public.alumni_members;
create trigger trg_alumni_members_registered_at
  before insert or update of is_registered_user, auth_uid
  on public.alumni_members
  for each row
  execute function public.alumni_members_registered_at_sync();

-- ---------------------------------------------------------------------------
-- 2. Publish-time roster snapshot (member-level)
-- ---------------------------------------------------------------------------
create table if not exists public.survey_roster_snapshots (
  survey_id uuid not null references public.surveys (id) on delete cascade,
  member_id uuid not null references public.alumni_members (id) on delete cascade,
  is_registered boolean not null,
  auth_uid uuid null,
  captured_at timestamptz not null default now(),
  primary key (survey_id, member_id)
);

create index if not exists survey_roster_snapshots_survey_idx
  on public.survey_roster_snapshots (survey_id);

comment on table public.survey_roster_snapshots is
  'Alumni list membership and registration flag frozen at first publish of a '
  'survey. Used by List Builder wave-scoped tallies. Rows are insert-once.';

alter table public.survey_roster_snapshots enable row level security;

drop policy if exists survey_roster_snapshots_admin_all
  on public.survey_roster_snapshots;
create policy survey_roster_snapshots_admin_all
  on public.survey_roster_snapshots
  for all to authenticated
  using ((select public.is_admin()))
  with check ((select public.is_admin()));

drop policy if exists active_caller_only on public.survey_roster_snapshots;
create policy active_caller_only
  on public.survey_roster_snapshots as restrictive
  for all to authenticated
  using ((select public.caller_is_active()))
  with check ((select public.caller_is_active()));

revoke all on public.survey_roster_snapshots from public, anon, authenticated;
grant select, insert on public.survey_roster_snapshots to authenticated;
grant all on public.survey_roster_snapshots to service_role;

-- ---------------------------------------------------------------------------
-- 3. Capture once (audience-matched active roster)
-- ---------------------------------------------------------------------------
create or replace function public.capture_survey_roster_snapshot(p_survey_id uuid)
returns integer
language plpgsql
security definer
set search_path = public
as $$
declare
  v_programs text[];
  v_batches text[];
  v_inserted integer := 0;
begin
  if p_survey_id is null then
    raise exception 'survey_id is required';
  end if;

  if exists (
    select 1 from public.survey_roster_snapshots s where s.survey_id = p_survey_id
  ) then
    return 0;
  end if;

  select
    coalesce(s.target_programs, '{}'::text[]),
    coalesce(s.target_batch_years, '{}'::text[])
  into v_programs, v_batches
  from public.surveys s
  where s.id = p_survey_id;

  if not found then
    raise exception 'Survey not found';
  end if;

  insert into public.survey_roster_snapshots (
    survey_id, member_id, is_registered, auth_uid, captured_at
  )
  select
    p_survey_id,
    m.id,
    (m.is_registered_user or m.auth_uid is not null),
    m.auth_uid,
    now()
  from public.alumni_members m
  where not coalesce(m.is_deactivated, false)
    and (
      cardinality(v_programs) = 0
      or m.course = any (v_programs)
    )
    and (
      cardinality(v_batches) = 0
      or coalesce(nullif(btrim(m.year_graduated), ''), '') = any (v_batches)
    );

  get diagnostics v_inserted = row_count;
  return v_inserted;
end;
$$;

revoke all on function public.capture_survey_roster_snapshot(uuid)
  from public, anon;
grant execute on function public.capture_survey_roster_snapshot(uuid)
  to authenticated, service_role;

commit;
