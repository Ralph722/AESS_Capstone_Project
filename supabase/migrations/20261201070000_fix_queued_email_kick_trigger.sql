-- The insert kick used FOR EACH STATEMENT but referenced NEW, so it never
-- dispatched and event/job emails waited for the hourly cron (~up to 60s+).
-- Match push kick: statement-level, no NEW, always try dispatch.

create or replace function public.kick_queued_notification_email()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  begin
    perform public.queued_notification_email_dispatch();
  exception when others then
    raise warning 'kick_queued_notification_email: %', sqlerrm;
  end;
  return null;
end;
$$;

drop trigger if exists trg_kick_queued_notification_email
  on public.notification_deliveries;
create trigger trg_kick_queued_notification_email
after insert on public.notification_deliveries
for each statement
execute function public.kick_queued_notification_email();

comment on function public.kick_queued_notification_email() is
  'After any notification_deliveries insert, kick queued email dispatch '
  '(event/job). Safe no-op when nothing is due.';
