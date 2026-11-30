-- Align event audience notification recipients with notification_active_alumni_ids.

begin;

create or replace function public.notification_event_audience_ids(
  p_target_batch_years text[]
)
returns uuid[]
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  has_batches boolean;
  ids uuid[];
begin
  select exists (
    select 1 from unnest(coalesce(p_target_batch_years, '{}'::text[])) t
    where trim(t) <> ''
  ) into has_batches;

  if not has_batches then
    return public.notification_active_alumni_ids();
  end if;

  select coalesce(array_agg(a.uid), '{}'::uuid[])
  into ids
  from unnest(public.notification_active_alumni_ids()) as a(uid)
  join public.users u on u.id = a.uid
  where public.batch_targets_include(
    p_target_batch_years,
    substring(trim(coalesce(u.year_graduated, '')) from '\d{4}')
  );

  return ids;
end;
$$;

commit;
