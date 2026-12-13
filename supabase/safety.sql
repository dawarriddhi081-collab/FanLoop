-- Safety: names stay hidden until you join a group, new venues need approval, and players can
-- report and block. Run once in the Supabase SQL editor, after womens-padel.sql. Safe to run again.
--
-- To approve a venue: Table Editor > venues > set "approved" to true.
-- To read reports:    Table Editor > reports. Nobody is alerted, so look there regularly.

-- ---------------------------------------------------------------- venue approval

-- Venues that already exist are approved. Ones created from now on wait for you.
alter table public.venues add column if not exists approved boolean not null default true;
alter table public.venues alter column approved set default false;

create or replace function public.venue_visible(p_venue text) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from venues where id = p_venue and (approved or owner_id = auth.uid()))
$$;

drop policy if exists read_venues on public.venues;
create policy read_venues on public.venues for select to authenticated
  using (approved or owner_id = auth.uid());
drop policy if exists read_courts on public.courts;
create policy read_courts on public.courts for select to authenticated using (public.venue_visible(venue_id));
drop policy if exists read_events on public.events;
create policy read_events on public.events for select to authenticated using (public.venue_visible(venue_id));
drop policy if exists read_staff on public.staff;
create policy read_staff on public.staff for select to authenticated using (public.venue_visible(venue_id));

create or replace function public.check_booking_venue() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if not exists (select 1 from courts c join venues v on v.id = c.venue_id where c.id = new.court_id and v.approved) then
    raise exception 'That venue is not open for bookings yet';
  end if;
  return new;
end $$;
drop trigger if exists venue_check on public.bookings;
create trigger venue_check before insert on public.bookings
  for each row execute function public.check_booking_venue();

-- ---------------------------------------------------------------- blocks and reports

create table if not exists public.blocks (
  blocker_id  uuid not null references public.players (id) on delete cascade,
  blocked_id  uuid not null references public.players (id) on delete cascade,
  created_at  timestamptz not null default now(),
  primary key (blocker_id, blocked_id),
  check (blocker_id <> blocked_id)
);

create table if not exists public.reports (
  id           uuid primary key default gen_random_uuid(),
  reporter_id  uuid not null references public.players (id) on delete cascade,
  reported_id  uuid not null references public.players (id) on delete cascade,
  reason       text not null check (reason in ('uncomfortable', 'not_who_they_say', 'no_show', 'other')),
  details      text not null default '' check (char_length(details) <= 500),
  status       text not null default 'open',
  created_at   timestamptz not null default now()
);

-- No policies: the app can only use the functions below.
alter table public.blocks  enable row level security;
alter table public.reports enable row level security;
revoke all on public.blocks, public.reports from anon, authenticated;

create or replace function public.is_blocked(p_a uuid, p_b uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from blocks
                 where (blocker_id = p_a and blocked_id = p_b) or (blocker_id = p_b and blocked_id = p_a))
$$;

create or replace function public.block_player(p_id uuid) returns void
language plpgsql security definer set search_path = public as $$
begin
  if p_id = auth.uid() or not exists (select 1 from players where id = auth.uid())
     or not exists (select 1 from players where id = p_id) then
    raise exception 'That player cannot be blocked';
  end if;
  insert into blocks (blocker_id, blocked_id) values (auth.uid(), p_id) on conflict do nothing;
  -- this also stops either of you seeing the other's email
  delete from play_requests
  where (from_id = auth.uid() and to_id = p_id) or (from_id = p_id and to_id = auth.uid());
end $$;

create or replace function public.unblock_player(p_id uuid) returns void
language sql security definer set search_path = public as $$
  delete from blocks where blocker_id = auth.uid() and blocked_id = p_id
$$;

create or replace function public.my_blocks() returns table (player_id uuid, name text)
language sql stable security definer set search_path = public as $$
  select b.blocked_id, short_name(a.full_name)
  from blocks b join accounts a on a.id = b.blocked_id
  where b.blocker_id = auth.uid()
  order by b.created_at desc
$$;

create or replace function public.report_player(p_id uuid, p_reason text, p_details text, p_block boolean) returns void
language plpgsql security definer set search_path = public as $$
begin
  if p_id = auth.uid() or not exists (select 1 from players where id = auth.uid())
     or not exists (select 1 from players where id = p_id) then
    raise exception 'That player cannot be reported';
  end if;
  if (select count(*) from reports where reporter_id = auth.uid() and created_at > now() - interval '1 day') >= 10 then
    raise exception 'You have sent a lot of reports today. Please try again tomorrow.';
  end if;
  insert into reports (reporter_id, reported_id, reason, details)
  values (auth.uid(), p_id, p_reason, left(coalesce(p_details, ''), 500));
  if p_block then
    perform block_player(p_id);
  end if;
end $$;

create or replace function public.check_blocked_request() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if is_blocked(new.from_id, new.to_id) then
    raise exception 'You cannot invite this player';
  end if;
  return new;
end $$;
drop trigger if exists block_check on public.play_requests;
create trigger block_check before insert on public.play_requests
  for each row execute function public.check_blocked_request();

-- A women's group never takes two people where one has blocked the other.
create or replace function public.check_session_signup() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if not exists (select 1 from events e join venues v on v.id = e.venue_id where e.id = new.event_id and v.approved) then
    raise exception 'That venue is not open for bookings yet';
  end if;
  if exists (select 1 from events e join event_signups s on s.event_id = e.id and s.status = 'confirmed'
             where e.id = new.event_id and e.women_only and is_blocked(s.player_id, new.player_id)) then
    raise exception 'This session is not available to you';
  end if;
  return new;
end $$;
drop trigger if exists safety_check on public.event_signups;
create trigger safety_check before insert on public.event_signups
  for each row execute function public.check_session_signup();

-- ---------------------------------------------------------------- what people can see

create or replace function public.me() returns jsonb
language sql stable security definer set search_path = public as $$
  select jsonb_build_object(
    'id', a.id, 'role', a.role, 'name', a.full_name,
    'email', (select email from auth.users where id = a.id),
    'venue_id', (select id from venues where owner_id = a.id order by name limit 1),
    'venue_approved', (select approved from venues where owner_id = a.id order by name limit 1),
    'profile', (
      select jsonb_build_object(
        'age', p.age, 'area', p.area, 'confidence', p.confidence, 'social', p.social_preference,
        'days', p.preferred_days, 'times', p.preferred_times, 'woman', p.woman_confirmed,
        'sports', coalesce((select jsonb_object_agg(ps.sport_id, ps.skill)
                            from player_sports ps where ps.player_id = p.id), '{}'::jsonb))
      from players p where p.id = a.id))
  from accounts a where a.id = auth.uid()
$$;

-- Before you join a session: how experienced each member is and your fit with the group, nothing
-- that identifies anyone. After you join: first name and initial.
drop function if exists public.womens_groups();
create function public.womens_groups()
returns table (event_id text, player_id uuid, is_me boolean, name text, experience int, confidence int,
               social text, score int, request_status text, unavailable boolean, i_blocked boolean)
language sql stable security definer set search_path = public as $$
  with mine as (
    select p.*, ps.skill from players p
    join player_sports ps on ps.player_id = p.id and ps.sport_id = 'padel'
    where p.id = auth.uid() and p.woman_confirmed
  ),
  members as (
    select s.event_id, s.created_at, p.id, p.id = m.id as is_me, a.full_name, ps.skill, p.confidence,
      p.social_preference, m.id as my_id,
      exists (select 1 from event_signups x
              where x.event_id = e.id and x.player_id = m.id and x.status = 'confirmed') as joined,
      is_blocked(m.id, p.id) as blocked,
      exists (select 1 from blocks b where b.blocker_id = m.id and b.blocked_id = p.id) as mine_block,
      case when p.id <> m.id then
        padel_fit(m.confidence, p.confidence, m.social_preference, p.social_preference, m.skill, ps.skill) end as fit
    from mine m
    join events e on e.women_only and e.status = 'scheduled' and e.event_date >= uk_now()::date
    join venues v on v.id = e.venue_id and v.approved
    join event_signups s on s.event_id = e.id and s.status = 'confirmed'
    join players p on p.id = s.player_id and p.woman_confirmed
    join player_sports ps on ps.player_id = p.id and ps.sport_id = 'padel'
    join accounts a on a.id = p.id
  ),
  shown as (
    select *, is_me or (joined and not blocked) as visible,
      round(avg(fit) over (partition by members.event_id))::int as group_fit
    from members
  )
  select s.event_id,
    case when s.visible then s.id end,
    s.is_me,
    case when s.visible then short_name(s.full_name) end,
    s.skill,
    case when s.visible then s.confidence end,
    case when s.visible then s.social_preference end,
    case when s.is_me then null when s.visible then s.fit when not s.joined then s.group_fit end,
    case when s.visible then
      (select r.status from play_requests r
       where r.sport_id = 'padel'
         and ((r.from_id = s.my_id and r.to_id = s.id) or (r.from_id = s.id and r.to_id = s.my_id))) end,
    s.blocked and not s.joined,
    s.mine_block
  from shown s
  order by s.created_at, 5
$$;

-- The same as before, without anyone you have blocked or who has blocked you.
create or replace function public.get_matches(p_sport text)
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
  where not is_blocked(m.id, p.id)
  order by 10 desc,
    (select count(*) from unnest(p.preferred_days) d where d = any (m.preferred_days))
    + (select count(*) from unnest(p.preferred_times) t where t = any (m.preferred_times)) desc,
    2
  limit 30
$$;

-- Now also says who the other person is, so they can be reported or blocked.
drop function if exists public.my_play_requests();
create function public.my_play_requests()
returns table (id text, incoming boolean, sport_id text, status text, name text, email text, other_id uuid)
language sql stable security definer set search_path = public as $$
  select r.id, r.to_id = auth.uid(), r.sport_id, r.status,
    case when r.status = 'accepted' then a.full_name else short_name(a.full_name) end,
    case when r.status = 'accepted' then u.email::text end,
    a.id
  from play_requests r
  join accounts a on a.id = case when r.to_id = auth.uid() then r.from_id else r.to_id end
  join auth.users u on u.id = a.id
  where auth.uid() in (r.from_id, r.to_id)
  order by r.created_at desc
$$;

-- ---------------------------------------------------------------- who may call what

revoke execute on function public.venue_visible(text), public.check_booking_venue(), public.is_blocked(uuid, uuid),
  public.block_player(uuid), public.unblock_player(uuid), public.my_blocks(),
  public.report_player(uuid, text, text, boolean), public.check_blocked_request(), public.check_session_signup(),
  public.womens_groups(), public.my_play_requests() from public, anon, authenticated;
grant execute on function public.venue_visible(text), public.block_player(uuid), public.unblock_player(uuid),
  public.my_blocks(), public.report_player(uuid, text, text, boolean), public.womens_groups(),
  public.my_play_requests() to authenticated;
