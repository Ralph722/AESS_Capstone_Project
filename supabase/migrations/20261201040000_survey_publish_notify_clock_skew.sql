-- Fix survey publish notification delay caused by client open_at slightly
-- ahead of database now(): notify_survey_published skipped, and in-app/push
-- waited for aess-notify-frequent (up to ~15 minutes). Email/SMS waited for
-- hourly crons because the publish kick never ran.
--
-- 1) Clamp open_at to now() on draft→published when client clock is ahead.
-- 2) Allow a small future skew in notification_survey_accepting as defense.
-- 3) Kick email/SMS dispatch from run_survey_open_notifications so the
--    frequent cron backfill also delivers those channels.

begin;

-- ---------------------------------------------------------------------------
-- Clamp open_at on first publish when the client clock is ahead of the DB.
-- ---------------------------------------------------------------------------
create or replace function public.surveys_clamp_open_at_on_publish()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  if new.status = 'published'
     and old.status is distinct from 'published' then
    if new.open_at is null then
      new.open_at := now();
    elsif new.open_at > now() then
      new.open_at := now();
    end if;
  end if;
  return new;
end;
$$;

drop trigger if exists trg_surveys_clamp_open_at_on_publish on public.surveys;
create trigger trg_surveys_clamp_open_at_on_publish
before update of status on public.surveys
for each row execute function public.surveys_clamp_open_at_on_publish();

comment on function public.surveys_clamp_open_at_on_publish() is
  'On draft→published: set open_at to now() when null or slightly in the future '
  '(client clock skew), so notify_survey_published can enqueue immediately.';

-- ---------------------------------------------------------------------------
-- Accepting window: tolerate a few minutes of clock skew.
-- ---------------------------------------------------------------------------
create or replace function public.notification_survey_accepting(s public.surveys)
returns boolean
language sql
stable
as $$
  select s.status = 'published'
    and coalesce(s.data->>'archived', 'false') <> 'true'
    and (s.open_at is null or s.open_at <= now() + interval '5 minutes')
    and (s.close_at is null or s.close_at > now());
$$;

-- ---------------------------------------------------------------------------
-- When frequent cron backfills "survey opened" notices, also kick email/SMS.
-- ---------------------------------------------------------------------------
create or replace function public.run_survey_open_notifications()
returns integer
language plpgsql
security definer
set search_path = public
as $$
declare
  s public.surveys%rowtype;
  sent integer := 0;
begin
  for s in
    select * from public.surveys sv
    where sv.open_at is not null
      and sv.open_at > now() - interval '2 days'
      and public.notification_survey_accepting(sv)
  loop
    sent := sent + public.notification_survey_assigned(
      s,
      array(
        select a.user_id from public.survey_assignments a
        where a.survey_id = s.id and a.status <> 'completed'
      )
    );
  end loop;

  if sent > 0 then
    begin
      perform public.scheduled_sms_dispatch();
    exception when others then
      raise warning 'run_survey_open_notifications sms dispatch: %', sqlerrm;
    end;
    begin
      perform public.scheduled_email_dispatch();
    exception when others then
      raise warning 'run_survey_open_notifications email dispatch: %', sqlerrm;
    end;
  end if;

  return sent;
end;
$$;

comment on function public.run_survey_open_notifications() is
  'Enqueue assigned in-app/push for surveys whose open_at recently arrived; '
  'when any were sent, also kick scheduled SMS/email dispatch.';

commit;
