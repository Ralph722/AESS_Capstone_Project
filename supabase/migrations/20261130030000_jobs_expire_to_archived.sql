-- Past-deadline active jobs archive automatically (Events finished → Archived parity).
-- Migrates legacy status='expired' rows into archived.

begin;

-- One-time: move leftover expired rows into the archive bin.
update public.jobs
set
  status = 'archived',
  data = coalesce(data, '{}'::jsonb)
    || jsonb_build_object(
      'status', 'archived',
      'isActive', false
    ),
  updated_at = now()
where status = 'expired';

create or replace function public.expire_past_deadline_jobs()
returns integer
language plpgsql
security definer
set search_path = public
as $$
declare
  n integer := 0;
  jwt_role text := coalesce(auth.role(), '');
begin
  -- Cron / service role, or signed-in admin (admin management screens).
  if jwt_role not in ('service_role', 'postgres')
     and not public.is_admin() then
    raise exception 'not authorized';
  end if;

  with due as (
    select j.id
    from public.jobs j
    where j.status = 'active'
      and public.notification_try_timestamptz(j.data->>'applicationDeadline')
          is not null
      and (
        public.notification_try_timestamptz(j.data->>'applicationDeadline')
          at time zone 'Asia/Manila'
      )::date
        < (now() at time zone 'Asia/Manila')::date
  ),
  updated as (
    update public.jobs j
    set
      status = 'archived',
      data = coalesce(j.data, '{}'::jsonb)
        || jsonb_build_object(
          'status', 'archived',
          'isActive', false
        ),
      updated_at = now()
    from due
    where j.id = due.id
    returning j.id
  )
  select count(*)::integer into n from updated;
  return coalesce(n, 0);
end;
$$;

revoke all on function public.expire_past_deadline_jobs() from public, anon;
grant execute on function public.expire_past_deadline_jobs() to authenticated, service_role;

commit;
