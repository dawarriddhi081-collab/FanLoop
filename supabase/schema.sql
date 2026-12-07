-- Fan Loop database. Run once in the Supabase SQL editor on a new project.
-- Security model: row level security is on for every table. Anything that involves
-- another person or money goes through a function that checks who is asking.

-- ---------------------------------------------------------------- tables

create table public.sports (
  id        text primary key default gen_random_uuid()::text,
  name      text not null unique check (char_length(name) between 2 and 40),
  category  text not null default 'Other'
);

create table public.accounts (
  id         uuid primary key references auth.users (id) on delete cascade,
  role       text not null default 'player' check (role in ('player', 'manager')),
  full_name  text not null default ''
);

create table public.players (
  id                 uuid primary key references public.accounts (id) on delete cascade,
  age                int  not null check (age between 18 and 99),
  area               text not null,
  confidence         int  not null check (confidence between 1 and 5),
  social_preference  text not null check (social_preference in ('casual', 'balanced', 'competitive')),
  preferred_days     text[] not null default '{}',
  preferred_times    text[] not null default '{}'
);

create table public.player_sports (
  player_id  uuid not null references public.players (id) on delete cascade,
  sport_id   text not null references public.sports (id),
  skill      int  not null check (skill between 1 and 5),
  primary key (player_id, sport_id)
);

create table public.venues (
  id        text primary key default gen_random_uuid()::text,
  name      text not null,
  type      text not null,
  area      text not null,
  address   text not null,
  owner_id  uuid references public.accounts (id) on delete set null
);

create table public.courts (
  id           text primary key default gen_random_uuid()::text,
  venue_id     text not null references public.venues (id) on delete cascade,
  sport_id     text not null references public.sports (id),
  name         text not null check (char_length(name) between 1 and 60),
  price_pence  int  not null check (price_pence between 0 and 100000),
  active       boolean not null default true
);

-- Weekly opening hours per court. weekday: 0 = Sunday ... 6 = Saturday.
create table public.availability (
  id          text primary key default gen_random_uuid()::text,
  court_id    text not null references public.courts (id) on delete cascade,
  weekday     int  not null check (weekday between 0 and 6),
  start_hour  int  not null check (start_hour between 0 and 23),
  end_hour    int  not null check (end_hour between 1 and 24),
  check (end_hour > start_hour)
);

create table public.staff (
  id        text primary key default gen_random_uuid()::text,
  venue_id  text not null references public.venues (id) on delete cascade,
  name      text not null check (char_length(name) between 1 and 80),
  role      text not null check (role in ('coach', 'organiser')),
  sport_id  text references public.sports (id),
  unique (id, venue_id)
);

create table public.events (
  id           text primary key default gen_random_uuid()::text,
  venue_id     text not null references public.venues (id) on delete cascade,
  sport_id     text not null references public.sports (id),
  staff_id     text,
  title        text not null check (char_length(title) between 1 and 100),
  social       text not null check (social in ('casual', 'balanced', 'competitive')),
  min_skill    int  not null check (min_skill between 1 and 5),
  max_skill    int  not null check (max_skill between 1 and 5),
  event_date   date not null,
  start_hour   int  not null check (start_hour between 0 and 23),
  capacity     int  not null check (capacity between 1 and 500),
  price_pence  int  not null check (price_pence between 0 and 100000),
  status       text not null default 'scheduled' check (status in ('scheduled', 'cancelled')),
  check (max_skill >= min_skill),
  -- the coach or organiser must work at the same venue
  foreign key (staff_id, venue_id) references public.staff (id, venue_id) on delete set null (staff_id)
);

create table public.bookings (
  id            text primary key default gen_random_uuid()::text,
  player_id     uuid not null references public.players (id) on delete cascade,
  court_id      text not null references public.courts (id) on delete cascade,
  booking_date  date not null,
  start_hour    int  not null check (start_hour between 0 and 23),
  amount_pence  int  not null,
  status        text not null default 'confirmed' check (status in ('confirmed', 'cancelled')),
  created_at    timestamptz not null default now()
);
-- two people can never hold the same court at the same time
create unique index bookings_one_per_slot on public.bookings (court_id, booking_date, start_hour)
  where status = 'confirmed';

create table public.event_signups (
  id          text primary key default gen_random_uuid()::text,
  event_id    text not null references public.events (id) on delete cascade,
  player_id   uuid not null references public.players (id) on delete cascade,
  status      text not null default 'confirmed' check (status in ('confirmed', 'cancelled')),
  created_at  timestamptz not null default now()
);
create unique index signups_once on public.event_signups (event_id, player_id) where status = 'confirmed';

-- Demo payments only: no card details are ever collected or stored.
create table public.payments (
  id            text primary key default gen_random_uuid()::text,
  player_id     uuid not null references public.players (id) on delete cascade,
  venue_id      text not null references public.venues (id) on delete cascade,
  booking_id    text references public.bookings (id) on delete cascade,
  signup_id     text references public.event_signups (id) on delete cascade,
  amount_pence  int  not null,
  status        text not null default 'demo_paid' check (status in ('demo_paid', 'demo_refunded')),
  reference     text not null,
  created_at    timestamptz not null default now()
);

create table public.play_requests (
  id          text primary key default gen_random_uuid()::text,
  from_id     uuid not null references public.players (id) on delete cascade,
  to_id       uuid not null references public.players (id) on delete cascade,
  sport_id    text not null references public.sports (id),
  status      text not null default 'pending' check (status in ('pending', 'accepted', 'declined')),
  created_at  timestamptz not null default now(),
  check (from_id <> to_id)
);
create unique index requests_once on public.play_requests
  (least(from_id, to_id), greatest(from_id, to_id), sport_id);

-- ---------------------------------------------------------------- new sign-ups

-- Every account starts as a player. register_venue() turns a brand new one into a venue account.
create function public.handle_new_user() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  insert into public.accounts (id, full_name)
  values (new.id, left(coalesce(new.raw_user_meta_data ->> 'full_name', ''), 80));
  return new;
end $$;

create trigger on_auth_user_created after insert on auth.users
  for each row execute function public.handle_new_user();

-- ---------------------------------------------------------------- helpers

create function public.owns_venue(p_venue text) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (
    select 1 from venues v join accounts a on a.id = v.owner_id
    where v.id = p_venue and v.owner_id = auth.uid() and a.role = 'manager')
$$;

create function public.owns_court(p_court text) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from courts c where c.id = p_court and owns_venue(c.venue_id))
$$;

create function public.is_manager() returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from accounts where id = auth.uid() and role = 'manager')
$$;

create function public.uk_now() returns timestamp
language sql stable set search_path = public as $$ select now() at time zone 'Europe/London' $$;

-- "Aisha Khan" becomes "Aisha K." until both people agree to connect.
create function public.short_name(p_name text) returns text
language sql immutable set search_path = public as $$
  select case when position(' ' in trim(p_name)) = 0 then trim(p_name)
    else split_part(trim(p_name), ' ', 1) || ' ' || left(regexp_replace(trim(p_name), '^.*\s', ''), 1) || '.' end
$$;

-- ---------------------------------------------------------------- row level security

alter table public.sports        enable row level security;
alter table public.accounts      enable row level security;
alter table public.players       enable row level security;
alter table public.player_sports enable row level security;
alter table public.venues        enable row level security;
alter table public.courts        enable row level security;
alter table public.availability  enable row level security;
alter table public.staff         enable row level security;
alter table public.events        enable row level security;
alter table public.bookings      enable row level security;
alter table public.event_signups enable row level security;
alter table public.payments      enable row level security;
alter table public.play_requests enable row level security;

create policy read_sports on public.sports for select to authenticated using (true);
create policy add_sports  on public.sports for insert to authenticated with check (public.is_manager());

create policy own_account on public.accounts for select to authenticated using (id = auth.uid());
create policy own_player  on public.players for select to authenticated using (id = auth.uid());
create policy own_sports  on public.player_sports for select to authenticated using (player_id = auth.uid());

create policy read_venues on public.venues for select to authenticated using (true);

create policy read_courts   on public.courts for select to authenticated using (true);
create policy add_courts    on public.courts for insert to authenticated with check (public.owns_venue(venue_id));
create policy change_courts on public.courts for update to authenticated
  using (public.owns_venue(venue_id)) with check (public.owns_venue(venue_id));

create policy read_hours   on public.availability for select to authenticated using (true);
create policy add_hours    on public.availability for insert to authenticated with check (public.owns_court(court_id));
create policy remove_hours on public.availability for delete to authenticated using (public.owns_court(court_id));

create policy read_staff   on public.staff for select to authenticated using (true);
create policy add_staff    on public.staff for insert to authenticated with check (public.owns_venue(venue_id));
create policy remove_staff on public.staff for delete to authenticated using (public.owns_venue(venue_id));

create policy read_events on public.events for select to authenticated using (true);
create policy add_events  on public.events for insert to authenticated with check (public.owns_venue(venue_id));

create policy see_bookings on public.bookings for select to authenticated
  using (player_id = auth.uid() or public.owns_court(court_id));
create policy see_signups on public.event_signups for select to authenticated
  using (player_id = auth.uid()
         or exists (select 1 from public.events e where e.id = event_id and public.owns_venue(e.venue_id)));
create policy see_payments on public.payments for select to authenticated
  using (player_id = auth.uid() or public.owns_venue(venue_id));
create policy see_requests on public.play_requests for select to authenticated
  using (from_id = auth.uid() or to_id = auth.uid());

-- Table permissions: nothing for signed-out visitors, and only the writes listed above.
revoke all on all tables in schema public from anon, authenticated;
grant select on all tables in schema public to authenticated;
grant insert on public.sports, public.courts, public.availability, public.staff, public.events to authenticated;
grant update on public.courts to authenticated;
grant delete on public.availability, public.staff to authenticated;

-- ---------------------------------------------------------------- profile

create function public.me() returns jsonb
language sql stable security definer set search_path = public as $$
  select jsonb_build_object(
    'id', a.id, 'role', a.role, 'name', a.full_name,
    'email', (select email from auth.users where id = a.id),
    'venue_id', (select id from venues where owner_id = a.id order by name limit 1),
    'profile', (
      select jsonb_build_object(
        'age', p.age, 'area', p.area, 'confidence', p.confidence, 'social', p.social_preference,
        'days', p.preferred_days, 'times', p.preferred_times,
        'sports', coalesce((select jsonb_object_agg(ps.sport_id, ps.skill)
                            from player_sports ps where ps.player_id = p.id), '{}'::jsonb))
      from players p where p.id = a.id))
  from accounts a where a.id = auth.uid()
$$;

create function public.save_player_profile(p jsonb) returns void
language plpgsql security definer set search_path = public as $$
declare
  v_name text := trim(p ->> 'name');
begin
  if not exists (select 1 from accounts where id = auth.uid() and role = 'player') then
    raise exception 'Only players can edit a player profile';
  end if;
  if v_name is null or char_length(v_name) not between 2 and 80 then
    raise exception 'Please enter your name';
  end if;
  if (p ->> 'age')::int < 18 then
    raise exception 'You must be 18 or over to use Fan Loop';
  end if;
  if (select count(*) from jsonb_object_keys(p -> 'sports')) = 0 then
    raise exception 'Choose at least one sport';
  end if;

  update accounts set full_name = v_name where id = auth.uid();

  insert into players (id, age, area, confidence, social_preference, preferred_days, preferred_times)
  values (auth.uid(), (p ->> 'age')::int, left(p ->> 'area', 60), (p ->> 'confidence')::int, p ->> 'social',
          array(select jsonb_array_elements_text(p -> 'days')),
          array(select jsonb_array_elements_text(p -> 'times')))
  on conflict (id) do update set
    age = excluded.age, area = excluded.area, confidence = excluded.confidence,
    social_preference = excluded.social_preference,
    preferred_days = excluded.preferred_days, preferred_times = excluded.preferred_times;

  delete from player_sports where player_id = auth.uid();
  insert into player_sports (player_id, sport_id, skill)
  select auth.uid(), key, value::int from jsonb_each_text(p -> 'sports');
end $$;

-- ---------------------------------------------------------------- venue sign-up

create function public.register_venue(p jsonb) returns text
language plpgsql security definer set search_path = public as $$
declare
  v_name    text := trim(coalesce(p ->> 'name', ''));
  v_type    text := coalesce(p ->> 'type', '');
  v_area    text := trim(coalesce(p ->> 'area', ''));
  v_address text := trim(coalesce(p ->> 'address', ''));
  v_venue   text;
begin
  -- the lock stops two quick clicks creating two venues
  perform 1 from accounts where id = auth.uid() and role = 'player' for update;
  if not found then
    raise exception 'This account already has a venue or cannot create one';
  end if;
  if exists (select 1 from players where id = auth.uid()) then
    raise exception 'This is a player account. Use a different email for your venue.';
  end if;
  if char_length(v_name) not between 2 and 80 then
    raise exception 'Enter the venue name';
  end if;
  if v_type not in ('Large leisure centre', 'Mid-size sports centre', 'Specialist club') then
    raise exception 'Choose the type of venue';
  end if;
  if char_length(v_area) not between 2 and 60 then
    raise exception 'Choose the area';
  end if;
  if char_length(v_address) not between 5 and 200 then
    raise exception 'Enter the venue address';
  end if;

  insert into venues (name, type, area, address, owner_id)
  values (v_name, v_type, v_area, v_address, auth.uid())
  returning id into v_venue;
  update accounts set role = 'manager' where id = auth.uid();
  return v_venue;
end $$;

-- ---------------------------------------------------------------- matching

-- Same sport required, then skill 50%, confidence 25%, social preference 25%.
-- Shared days and times only break ties. Keep in step with docs/js/matching.js.
create function public.get_matches(p_sport text)
returns table (player_id uuid, name text, age int, area text, skill int, confidence int,
               social text, days text[], times text[], score int, request_status text)
language sql stable security definer set search_path = public as $$
  with mine as (
    select p.*, ps.skill from players p
    join player_sports ps on ps.player_id = p.id and ps.sport_id = p_sport
    where p.id = auth.uid()
  )
  select p.id, short_name(a.full_name), p.age, p.area, ps.skill, p.confidence,
    p.social_preference, p.preferred_days, p.preferred_times,
    round(
        50 * (1 - abs(ps.skill - m.skill) / 4.0)
      + 25 * (1 - abs(p.confidence - m.confidence) / 4.0)
      + 25 * (case
                when p.social_preference = m.social_preference then 1.0
                when 'balanced' in (p.social_preference, m.social_preference) then 0.5
                else 0.0
              end))::int,
    (select r.status from play_requests r
     where r.sport_id = p_sport
       and ((r.from_id = m.id and r.to_id = p.id) or (r.from_id = p.id and r.to_id = m.id)))
  from mine m
  join player_sports ps on ps.sport_id = p_sport and ps.player_id <> m.id
  join players p on p.id = ps.player_id
  join accounts a on a.id = p.id
  order by 10 desc,
    (select count(*) from unnest(p.preferred_days) d where d = any (m.preferred_days))
    + (select count(*) from unnest(p.preferred_times) t where t = any (m.preferred_times)) desc,
    2
  limit 30
$$;

create function public.send_play_request(p_to uuid, p_sport text) returns void
language plpgsql security definer set search_path = public as $$
begin
  if p_to = auth.uid()
     or not exists (select 1 from player_sports where player_id = auth.uid() and sport_id = p_sport)
     or not exists (select 1 from player_sports where player_id = p_to and sport_id = p_sport) then
    raise exception 'You can only invite players who share this sport';
  end if;
  insert into play_requests (from_id, to_id, sport_id) values (auth.uid(), p_to, p_sport);
exception when unique_violation then
  raise exception 'There is already a request between you for this sport';
end $$;

create function public.respond_play_request(p_id text, p_accept boolean) returns void
language plpgsql security definer set search_path = public as $$
begin
  update play_requests set status = case when p_accept then 'accepted' else 'declined' end
  where id = p_id and to_id = auth.uid() and status = 'pending';
  if not found then
    raise exception 'That request is no longer waiting for you';
  end if;
end $$;

-- Email addresses are shared only once a request has been accepted.
create function public.my_play_requests()
returns table (id text, incoming boolean, sport_id text, status text, name text, email text)
language sql stable security definer set search_path = public as $$
  select r.id, r.to_id = auth.uid(), r.sport_id, r.status,
    case when r.status = 'accepted' then a.full_name else short_name(a.full_name) end,
    case when r.status = 'accepted' then u.email::text end
  from play_requests r
  join accounts a on a.id = case when r.to_id = auth.uid() then r.from_id else r.to_id end
  join auth.users u on u.id = a.id
  where auth.uid() in (r.from_id, r.to_id)
  order by r.created_at desc
$$;

-- ---------------------------------------------------------------- court bookings

create function public.booked_hours(p_court text, p_date date) returns setof int
language sql stable security definer set search_path = public as $$
  select start_hour from bookings
  where court_id = p_court and booking_date = p_date and status = 'confirmed'
$$;

create function public.book_court(p_court text, p_date date, p_hour int) returns text
language plpgsql security definer set search_path = public as $$
declare
  v_court courts%rowtype;
  v_booking text;
  v_ref text := 'FL-' || upper(substr(replace(gen_random_uuid()::text, '-', ''), 1, 8));
begin
  if not exists (select 1 from players where id = auth.uid()) then
    raise exception 'Complete your player profile first';
  end if;
  select * into v_court from courts where id = p_court and active;
  if not found then
    raise exception 'That court is not available';
  end if;
  if p_date + make_interval(hours => p_hour) <= uk_now() or p_date > uk_now()::date + 60 then
    raise exception 'Choose a time in the next 60 days';
  end if;
  if not exists (select 1 from availability where court_id = p_court
                 and weekday = extract(dow from p_date)::int
                 and p_hour >= start_hour and p_hour < end_hour) then
    raise exception 'The court is closed at that time';
  end if;

  -- the price comes from the database, never from the app
  insert into bookings (player_id, court_id, booking_date, start_hour, amount_pence)
  values (auth.uid(), p_court, p_date, p_hour, v_court.price_pence)
  returning id into v_booking;

  insert into payments (player_id, venue_id, booking_id, amount_pence, reference)
  values (auth.uid(), v_court.venue_id, v_booking, v_court.price_pence, v_ref);
  return v_ref;
exception when unique_violation then
  raise exception 'Someone has just booked that time';
end $$;

create function public.cancel_booking(p_id text) returns void
language plpgsql security definer set search_path = public as $$
begin
  update bookings set status = 'cancelled'
  where id = p_id and player_id = auth.uid() and status = 'confirmed'
    and booking_date + make_interval(hours => start_hour) > uk_now();
  if not found then
    raise exception 'That booking cannot be cancelled';
  end if;
  update payments set status = 'demo_refunded' where booking_id = p_id;
end $$;

-- ---------------------------------------------------------------- events

create function public.event_counts() returns table (event_id text, joined int)
language sql stable security definer set search_path = public as $$
  select event_id, count(*)::int from event_signups where status = 'confirmed' group by event_id
$$;

create function public.join_event(p_event text) returns text
language plpgsql security definer set search_path = public as $$
declare
  v_event events%rowtype;
  v_signup text;
  v_ref text := 'FL-' || upper(substr(replace(gen_random_uuid()::text, '-', ''), 1, 8));
begin
  if not exists (select 1 from players where id = auth.uid()) then
    raise exception 'Complete your player profile first';
  end if;
  -- lock the event so the last place cannot be sold twice
  select * into v_event from events where id = p_event for update;
  if not found or v_event.status <> 'scheduled'
     or v_event.event_date + make_interval(hours => v_event.start_hour) <= uk_now() then
    raise exception 'That event is not open';
  end if;
  if (select count(*) from event_signups where event_id = p_event and status = 'confirmed') >= v_event.capacity then
    raise exception 'That event is full';
  end if;

  insert into event_signups (event_id, player_id) values (p_event, auth.uid()) returning id into v_signup;
  insert into payments (player_id, venue_id, signup_id, amount_pence, reference)
  values (auth.uid(), v_event.venue_id, v_signup, v_event.price_pence, v_ref);
  return v_ref;
exception when unique_violation then
  raise exception 'You have already joined this event';
end $$;

create function public.cancel_signup(p_id text) returns void
language plpgsql security definer set search_path = public as $$
begin
  update event_signups s set status = 'cancelled'
  from events e
  where s.id = p_id and e.id = s.event_id and s.player_id = auth.uid() and s.status = 'confirmed'
    and e.event_date + make_interval(hours => e.start_hour) > uk_now();
  if not found then
    raise exception 'That place cannot be cancelled';
  end if;
  update payments set status = 'demo_refunded' where signup_id = p_id;
end $$;

create function public.cancel_event(p_event text) returns void
language plpgsql security definer set search_path = public as $$
begin
  update events set status = 'cancelled' where id = p_event and owns_venue(venue_id);
  if not found then
    raise exception 'You can only cancel events at your own venue';
  end if;
  update payments set status = 'demo_refunded'
  where signup_id in (select id from event_signups where event_id = p_event and status = 'confirmed');
  update event_signups set status = 'cancelled' where event_id = p_event;
end $$;

-- ---------------------------------------------------------------- activity lists

create function public.my_activity()
returns table (kind text, id text, title text, venue text, on_date date, start_hour int,
               amount_pence int, status text, reference text)
language sql stable security definer set search_path = public as $$
  select 'court', b.id, c.name, v.name, b.booking_date, b.start_hour, b.amount_pence, b.status, p.reference
  from bookings b
  join courts c on c.id = b.court_id
  join venues v on v.id = c.venue_id
  left join payments p on p.booking_id = b.id
  where b.player_id = auth.uid()
  union all
  select 'event', s.id, e.title, v.name, e.event_date, e.start_hour, p.amount_pence, s.status, p.reference
  from event_signups s
  join events e on e.id = s.event_id
  join venues v on v.id = e.venue_id
  left join payments p on p.signup_id = s.id
  where s.player_id = auth.uid()
  order by 5, 6
$$;

create function public.manager_activity()
returns table (kind text, id text, title text, player text, on_date date, start_hour int,
               amount_pence int, status text, reference text, event_id text)
language sql stable security definer set search_path = public as $$
  select 'court', b.id, c.name, a.full_name, b.booking_date, b.start_hour, b.amount_pence, b.status,
         p.reference, null::text
  from bookings b
  join courts c on c.id = b.court_id
  join accounts a on a.id = b.player_id
  left join payments p on p.booking_id = b.id
  where owns_venue(c.venue_id)
  union all
  select 'event', s.id, e.title, a.full_name, e.event_date, e.start_hour, p.amount_pence, s.status,
         p.reference, e.id
  from event_signups s
  join events e on e.id = s.event_id
  join accounts a on a.id = s.player_id
  left join payments p on p.signup_id = s.id
  where owns_venue(e.venue_id)
  order by 5, 6
$$;

-- Only signed-in people may call functions.
revoke execute on all functions in schema public from public, anon;
grant execute on all functions in schema public to authenticated;
revoke execute on function public.handle_new_user() from authenticated;
