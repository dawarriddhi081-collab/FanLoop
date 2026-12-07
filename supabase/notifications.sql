-- Phone notifications. Run once in the Supabase SQL editor, after schema.sql.
-- The URL and publishable key near the bottom belong to this Supabase project.

create extension if not exists pg_net with schema extensions;

-- One row per phone or browser that has turned notifications on.
create table if not exists public.push_subscriptions (
  endpoint    text primary key,
  user_id     uuid not null references public.accounts (id) on delete cascade,
  p256dh      text not null check (char_length(p256dh) between 80 and 100),
  auth        text not null check (char_length(auth) between 16 and 40),
  created_at  timestamptz not null default now(),
  -- only real browser push services, so the sender can never be pointed anywhere else
  check (char_length(endpoint) <= 1000 and endpoint ~
    '^https://(fcm\.googleapis\.com|updates\.push\.services\.mozilla\.com|[a-z0-9-]+\.push\.apple\.com|[a-z0-9-]+\.notify\.windows\.com)/')
);

create table if not exists public.notifications (
  id          uuid primary key default gen_random_uuid(),
  user_id     uuid not null references public.accounts (id) on delete cascade,
  title       text not null,
  body        text not null,
  created_at  timestamptz not null default now(),
  sent_at     timestamptz
);

-- No policies: the app can only use the two functions below. The sender uses the secret key.
alter table public.push_subscriptions enable row level security;
alter table public.notifications      enable row level security;
revoke all on public.push_subscriptions, public.notifications from anon, authenticated;
grant select, insert, update, delete on public.push_subscriptions, public.notifications to service_role;

create or replace function public.save_push_subscription(p_endpoint text, p_p256dh text, p_auth text) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not exists (select 1 from accounts where id = auth.uid()) then
    raise exception 'Log in first';
  end if;
  insert into push_subscriptions (endpoint, user_id, p256dh, auth)
  values (p_endpoint, auth.uid(), p_p256dh, p_auth)
  on conflict (endpoint) do update
    set user_id = excluded.user_id, p256dh = excluded.p256dh, auth = excluded.auth, created_at = now();
end $$;

create or replace function public.delete_push_subscription(p_endpoint text) returns void
language sql security definer set search_path = public as $$
  delete from push_subscriptions where endpoint = p_endpoint and user_id = auth.uid()
$$;

-- Queue a message, only for people who have a device listening.
create or replace function public.notify_user(p_user uuid, p_title text, p_body text) returns void
language sql security definer set search_path = public as $$
  insert into notifications (user_id, title, body)
  select p_user, left(p_title, 80), left(p_body, 200)
  where exists (select 1 from push_subscriptions where user_id = p_user)
$$;

create or replace function public.notify_play_request() returns trigger
language plpgsql security definer set search_path = public as $$
declare
  v_sport text := (select name from sports where id = new.sport_id);
begin
  if tg_op = 'INSERT' and new.status = 'pending' then
    perform notify_user(new.to_id, 'New invite to play',
      short_name((select full_name from accounts where id = new.from_id)) || ' wants to play ' || v_sport);
  elsif tg_op = 'UPDATE' and old.status = 'pending' and new.status = 'accepted' then
    perform notify_user(new.from_id, 'Invite accepted',
      (select full_name from accounts where id = new.to_id) || ' accepted your ' || v_sport || ' invite');
  end if;
  return new;
end $$;

create or replace function public.notify_booking() returns trigger
language plpgsql security definer set search_path = public as $$
declare
  v_court  text;
  v_venue  text;
  v_owner  uuid;
  v_player text := (select full_name from accounts where id = new.player_id);
  v_when   text := to_char(new.booking_date, 'Dy FMDD Mon') || ' at ' || lpad(new.start_hour::text, 2, '0') || ':00';
begin
  select c.name, v.name, v.owner_id into v_court, v_venue, v_owner
  from courts c join venues v on v.id = c.venue_id where c.id = new.court_id;

  if tg_op = 'INSERT' and new.status = 'confirmed' then
    perform notify_user(new.player_id, 'Court booked', v_court || ' at ' || v_venue || ', ' || v_when);
    perform notify_user(v_owner, 'New court booking', v_player || ' booked ' || v_court || ', ' || v_when);
  elsif tg_op = 'UPDATE' and old.status = 'confirmed' and new.status = 'cancelled' then
    perform notify_user(v_owner, 'Booking cancelled', v_player || ' cancelled ' || v_court || ', ' || v_when);
  end if;
  return new;
end $$;

create or replace function public.notify_signup() returns trigger
language plpgsql security definer set search_path = public as $$
declare
  v_event  public.events%rowtype;
  v_venue  text;
  v_owner  uuid;
  v_player text := (select full_name from accounts where id = new.player_id);
  v_when   text;
begin
  select * into v_event from events where id = new.event_id;
  select name, owner_id into v_venue, v_owner from venues where id = v_event.venue_id;
  v_when := to_char(v_event.event_date, 'Dy FMDD Mon') || ' at ' || lpad(v_event.start_hour::text, 2, '0') || ':00';

  if tg_op = 'INSERT' and new.status = 'confirmed' then
    perform notify_user(new.player_id, 'Your place is confirmed', v_event.title || ' at ' || v_venue || ', ' || v_when);
    perform notify_user(v_owner, 'New event sign-up', v_player || ' joined ' || v_event.title || ', ' || v_when);
  elsif tg_op = 'UPDATE' and old.status = 'confirmed' and new.status = 'cancelled' then
    if v_event.status = 'cancelled' then
      perform notify_user(new.player_id, 'Event cancelled',
        v_event.title || ', ' || v_when || ' is off. Your demo payment is refunded.');
    else
      perform notify_user(v_owner, 'Sign-up cancelled', v_player || ' left ' || v_event.title || ', ' || v_when);
    end if;
  end if;
  return new;
end $$;

-- Hand each queued message to the send-push function. A problem here never blocks a booking.
create or replace function public.send_notification() returns trigger
language plpgsql security definer set search_path = public, extensions as $$
begin
  perform net.http_post(
    url     := 'https://lupxefbzualbqccygylv.supabase.co/functions/v1/send-push',
    body    := jsonb_build_object('id', new.id),
    headers := jsonb_build_object('Content-Type', 'application/json',
                                  'apikey', 'sb_publishable_ZvL--ORaysLIsjhDX7HT5Q_OQwND2zP'));
  return new;
exception when others then
  raise warning 'Notification not sent: %', sqlerrm;
  return new;
end $$;

drop trigger if exists notify_on_request on public.play_requests;
create trigger notify_on_request after insert or update of status on public.play_requests
  for each row execute function public.notify_play_request();
drop trigger if exists notify_on_booking on public.bookings;
create trigger notify_on_booking after insert or update of status on public.bookings
  for each row execute function public.notify_booking();
drop trigger if exists notify_on_signup on public.event_signups;
create trigger notify_on_signup after insert or update of status on public.event_signups
  for each row execute function public.notify_signup();
drop trigger if exists send_on_queue on public.notifications;
create trigger send_on_queue after insert on public.notifications
  for each row execute function public.send_notification();

-- Nobody may queue a message themselves; only the triggers above do.
revoke execute on function public.notify_user(uuid, text, text), public.notify_play_request(),
  public.notify_booking(), public.notify_signup(), public.send_notification()
  from public, anon, authenticated;
revoke execute on function public.save_push_subscription(text, text, text), public.delete_push_subscription(text)
  from public, anon;
grant execute on function public.save_push_subscription(text, text, text), public.delete_push_subscription(text)
  to authenticated;
