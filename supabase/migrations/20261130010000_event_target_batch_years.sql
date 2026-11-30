-- Event audience targeting by batch year (empty array = all batches).
-- Keeps events.batch_year as a denormalized display label.

begin;

alter table public.events
  add column if not exists target_batch_years text[] not null default '{}'::text[];

comment on column public.events.target_batch_years is
  'Alumni batch years that can see this event. Empty = all batches. '
  'batch_year remains a denormalized display label.';

-- Backfill from the legacy single-label column when possible.
update public.events e
set target_batch_years = array[trim(e.batch_year)]
where coalesce(cardinality(e.target_batch_years), 0) = 0
  and nullif(trim(e.batch_year), '') is not null
  and lower(trim(e.batch_year)) not in ('all', 'all batches', 'all years')
  and trim(e.batch_year) ~ '^\d{4}$';

update public.events e
set target_batch_years = array[trim(e.batch_year)]
where coalesce(cardinality(e.target_batch_years), 0) = 0
  and nullif(trim(e.batch_year), '') is not null
  and lower(trim(e.batch_year)) not in ('all', 'all batches', 'all years')
  and trim(e.batch_year) !~ '^\d{4}$';

-- Alumni ids that match an event's batch targets (empty = everyone).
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

  select coalesce(array_agg(u.id), '{}'::uuid[])
  into ids
  from public.users u
  where coalesce(u.role, 'user') <> 'admin'
    and u.deactivated_at is null
    and u.anonymized_at is null
    and public.batch_targets_include(
      p_target_batch_years,
      substring(trim(coalesce(u.year_graduated, '')) from '\d{4}')
    );

  return ids;
end;
$$;

revoke all on function public.notification_event_audience_ids(text[])
  from public, anon, authenticated;
grant execute on function public.notification_event_audience_ids(text[])
  to service_role;

-- Publish / schedule notifications respect event audience.
create or replace function public.notify_event_changes()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  everyone uuid[];
  rsvp uuid[];
  date_label text;
  payload jsonb;
  route text := 'event/' || new.id::text;
  title text;
  body text;
  key text;
begin
  begin
    payload := jsonb_build_object(
      'relatedId', new.id::text,
      'eventId', new.id::text,
      'eventTitle', new.theme
    );

    if tg_op = 'INSERT' then
      if coalesce(new.status, 'Active') <> 'Active' or coalesce(new.cancelled, false) then
        return new;
      end if;
      date_label := to_char(new.date at time zone 'Asia/Manila', 'Mon FMDD, YYYY');
      perform public.enqueue_notifications(
        public.notification_event_audience_ids(new.target_batch_years),
        'event',
        'New Event: ' || new.theme,
        'A new event has been scheduled on ' || date_label,
        payload || jsonb_build_object(
          'eventDate', date_label,
          'kind', 'event_published'
        ),
        'normal',
        'event:' || new.id::text || ':created',
        route
      );
      return new;
    end if;

    if coalesce(new.status, '') = 'Archived' then
      return new;
    end if;

    -- Draft → Active publish (or any non-Active → Active).
    if coalesce(old.status, '') <> 'Active'
       and coalesce(new.status, '') = 'Active'
       and not coalesce(new.cancelled, false) then
      date_label := to_char(new.date at time zone 'Asia/Manila', 'Mon FMDD, YYYY');
      perform public.enqueue_notifications(
        public.notification_event_audience_ids(new.target_batch_years),
        'event',
        'New Event: ' || new.theme,
        'A new event has been scheduled on ' || date_label,
        payload || jsonb_build_object(
          'eventDate', date_label,
          'kind', 'event_published'
        ),
        'normal',
        'event:' || new.id::text || ':created',
        route
      );
      return new;
    end if;

    everyone := public.notification_event_audience_ids(new.target_batch_years);
    rsvp := array(
      select r.user_id from public.event_rsvps r
      where r.event_id = new.id and r.status in ('going', 'interested')
    );

    if coalesce(new.cancelled, false) and not coalesce(old.cancelled, false) then
      title := 'Event cancelled: ' || new.theme;
      body := 'The event "' || new.theme || '" has been cancelled.';
      key := 'event:' || new.id::text || ':cancelled';
      perform public.enqueue_notifications(rsvp, 'event', title, body, payload, 'high', key, route, true);
      perform public.enqueue_notifications(everyone, 'event', title, body, payload, 'normal', key, route, false);
      return new;
    end if;

    if coalesce(new.cancelled, false) then
      return new;
    end if;

    if new.venue is distinct from old.venue
       or new.venue_latitude is distinct from old.venue_latitude
       or new.venue_longitude is distinct from old.venue_longitude then
      title := new.theme;
      body := 'Venue updated to ' || coalesce(new.venue, '') || '.';
      key := 'event:' || new.id::text || ':venue:'
        || md5(coalesce(new.venue, '') || '|' || coalesce(new.venue_latitude::text, '')
               || '|' || coalesce(new.venue_longitude::text, ''));
    elsif new.date is distinct from old.date
       or new.start_time is distinct from old.start_time
       or new.end_time is distinct from old.end_time then
      title := new.theme;
      body := 'Schedule updated for ' || new.theme || '.';
      key := 'event:' || new.id::text || ':schedule:'
        || md5(coalesce(new.date::text, '') || '|' || coalesce(new.start_time, '')
               || '|' || coalesce(new.end_time, ''));
    else
      return new;
    end if;

    perform public.enqueue_notifications(rsvp, 'event', title, body, payload, 'high', key, route, true);
    perform public.enqueue_notifications(everyone, 'event', title, body, payload, 'normal', key, route, false);
  exception when others then
    raise warning 'notify_event_changes(%): %', new.id, sqlerrm;
  end;
  return new;
end;
$$;

commit;
