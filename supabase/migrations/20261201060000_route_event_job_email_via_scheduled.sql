-- send-queued-notification-emails currently returns platform 500 on every
-- invoke (boot failure). Route event/job queued email dispatch through the
-- healthy send-scheduled-emails function, which now also drains
-- claim_queued_notification_emails.

create or replace function public.queued_notification_email_dispatch()
returns boolean
language plpgsql
security definer
set search_path = public
as $$
declare
  push_url text;
  url text;
  secret text;
begin
  if not exists (
    select 1 from public.notification_deliveries
    where channel = 'email'
      and (
        (status = 'queued' and scheduled_at <= now())
        or (status = 'sending' and claimed_at < now() - interval '5 minutes')
      )
  ) then
    return false;
  end if;

  select decrypted_secret into push_url from vault.decrypted_secrets where name = 'push_dispatch_url';
  select decrypted_secret into secret from vault.decrypted_secrets where name = 'push_dispatch_secret';
  if coalesce(push_url, '') = '' or coalesce(secret, '') = '' then
    return false;
  end if;

  -- Prefer the healthy scheduled-email worker (also drains event/job queue).
  url := replace(push_url, '/send-push', '/send-scheduled-emails');
  if url = push_url then
    return false;
  end if;

  perform net.http_post(
    url := url,
    headers := jsonb_build_object(
      'Content-Type', 'application/json',
      'x-dispatch-secret', secret
    ),
    body := '{}'::jsonb,
    timeout_milliseconds := 55000
  );
  return true;
exception when others then
  raise warning 'queued_notification_email_dispatch: %', sqlerrm;
  return false;
end;
$$;

comment on function public.queued_notification_email_dispatch() is
  'POSTs to send-scheduled-emails (which drains event/job queued emails). '
  'Hourly aess-email-event-job and insert kick both use this.';
