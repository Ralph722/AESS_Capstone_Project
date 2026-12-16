-- Kick event/job email dispatch as soon as a delivery is queued, instead of
-- waiting for hourly aess-email-event-job. Mirrors push kick-on-insert.

create or replace function public.kick_queued_notification_email()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  if new.channel = 'email' and new.status = 'queued' then
    begin
      perform public.queued_notification_email_dispatch();
    exception when others then
      raise warning 'kick_queued_notification_email(%): %', new.id, sqlerrm;
    end;
  end if;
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
  'After email deliveries are queued (event/job notices), POST to '
  'send-queued-notification-emails via queued_notification_email_dispatch.';
