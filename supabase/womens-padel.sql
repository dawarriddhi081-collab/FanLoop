-- Women's beginner padel. Run once in the Supabase SQL editor, after schema.sql.
-- It only adds things: no existing account, venue, court, booking or sport is removed.
-- Safe to run again.

alter table public.players add column if not exists woman_confirmed boolean not null default false;
alter table public.events  add column if not exists women_only boolean not null default false;

-- ---------------------------------------------------------------- profile

-- The same as before, plus "woman" so the app knows whether to show padel groups.
create or replace function public.me() returns jsonb
language sql stable security definer set search_path = public as $$
  select jsonb_build_object(
    'id', a.id, 'role', a.role, 'name', a.full_name,
    'email', (select email from auth.users where id = a.id),
    'venue_id', (select id from venues where owner_id = a.id order by name limit 1),
    'profile', (
      select jsonb_build_object(
        'age', p.age, 'area', p.area, 'confidence', p.confidence, 'social', p.social_preference,
        'days', p.preferred_days, 'times', p.preferred_times, 'woman', p.woman_confirmed,
        'sports', coalesce((select jsonb_object_agg(ps.sport_id, ps.skill)
                            from player_sports ps where ps.player_id = p.id), '{}'::jsonb))
      from players p where p.id = a.id))
  from accounts a where a.id = auth.uid()
$$;

-- A player says she is a woman and how much padel she has played. This is self-declared.
create or replace function public.join_womens_padel(p_experience int) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not exists (select 1 from players where id = auth.uid() and age >= 18) then
    raise exception 'Complete your player profile first';
  end if;
  if p_experience is null or p_experience not between 1 and 3 then
    raise exception 'Choose how much padel you have played';
  end if;
  update players set woman_confirmed = true where id = auth.uid();
  insert into player_sports (player_id, sport_id, skill) values (auth.uid(), 'padel', p_experience)
  on conflict (player_id, sport_id) do update set skill = excluded.skill;
end $$;

-- ---------------------------------------------------------------- group fit

-- Beginners are matched on confidence 40%, social preference 35%, experience 25%.
-- Keep in step with groupScore() in docs/js/matching.js.
create or replace function public.padel_fit(c1 int, c2 int, s1 text, s2 text, e1 int, e2 int) returns int
language sql immutable set search_path = public as $$
  select round(
      40 * (1 - abs(c1 - c2) / 4.0)
    + 35 * (case when s1 = s2 then 1.0 when 'balanced' in (s1, s2) then 0.5 else 0.0 end)
    + 25 * greatest(0.0, 1 - abs(e1 - e2) / 2.0))::int
$$;

-- Who is in each upcoming women's session. Only women who have joined women's padel get any rows,
-- and they see first names and an initial, never emails.
create or replace function public.womens_groups()
returns table (event_id text, player_id uuid, is_me boolean, name text, experience int,
               confidence int, social text, score int, request_status text)
language sql stable security definer set search_path = public as $$
  with mine as (
    select p.*, ps.skill from players p
    join player_sports ps on ps.player_id = p.id and ps.sport_id = 'padel'
    where p.id = auth.uid() and p.woman_confirmed
  )
  select s.event_id, p.id, p.id = m.id, short_name(a.full_name), ps.skill, p.confidence, p.social_preference,
    case when p.id <> m.id then
      padel_fit(m.confidence, p.confidence, m.social_preference, p.social_preference, m.skill, ps.skill) end,
    (select r.status from play_requests r
     where r.sport_id = 'padel'
       and ((r.from_id = m.id and r.to_id = p.id) or (r.from_id = p.id and r.to_id = m.id)))
  from mine m
  join events e on e.women_only and e.status = 'scheduled' and e.event_date >= uk_now()::date
  join event_signups s on s.event_id = e.id and s.status = 'confirmed'
  join players p on p.id = s.player_id and p.woman_confirmed
  join player_sports ps on ps.player_id = p.id and ps.sport_id = 'padel'
  join accounts a on a.id = p.id
  order by s.created_at, 4
$$;

-- ---------------------------------------------------------------- rules

create or replace function public.check_womens_signup() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if exists (select 1 from events where id = new.event_id and women_only)
     and not exists (select 1 from players where id = new.player_id and woman_confirmed) then
    raise exception 'This session is for women. Open Women''s padel to join.';
  end if;
  return new;
end $$;

drop trigger if exists womens_signup_check on public.event_signups;
create trigger womens_signup_check before insert on public.event_signups
  for each row execute function public.check_womens_signup();

create or replace function public.check_womens_event() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if new.women_only and (new.sport_id <> 'padel' or new.staff_id is null) then
    raise exception 'A women''s session must be padel and have a named host';
  end if;
  return new;
end $$;

drop trigger if exists womens_event_check on public.events;
create trigger womens_event_check before insert on public.events
  for each row execute function public.check_womens_event();

revoke execute on function public.join_womens_padel(int), public.womens_groups(), public.padel_fit(int, int, text, text, int, int),
  public.check_womens_signup(), public.check_womens_event() from public, anon, authenticated;
grant execute on function public.join_womens_padel(int), public.womens_groups() to authenticated;

-- ---------------------------------------------------------------- demo data (generated by scripts/womens_padel.py)

begin;

insert into public.sports (id, name, category) values ('padel', 'Padel', 'Racket') on conflict do nothing;

update public.players set woman_confirmed = true where id in ('837cbe37-00da-5e75-acaa-b88c595ae992', 'bd79ddb7-b222-5399-b430-6245d4aefbd1', 'e9845d31-7bdd-5705-852f-191833ac359b', '9bcfbcd5-e163-556b-88d8-757c18296958', 'daccb116-85a7-51d6-af94-e0662907f3f9', 'd8c8af0d-6cf4-5dcc-bcfb-bdaecb59af90', '89ef2054-955d-5be6-a0bf-07ec5cd0a775', '320674b6-3279-5409-922f-489d164ea63b', '83d65a85-8a1e-59b1-8692-d9d89a1addae', '30532c9c-b0b1-5bcd-8fcb-c5fe4235c871', '351c68e3-cec3-56c9-8a1c-c4296055510a', '93b6dd93-5ac8-5b94-a5d3-2eec87ef7989', 'b417a3ed-f134-5851-a7f4-64b8e021e0f3', '4e62d5d8-d0d4-573d-bb91-c508c481e4d4', '3349c656-66cd-55d1-b365-190a4b34aa01', 'ae133f99-6dd1-5730-80ee-73d71f5fc7e3', '876ff89e-9e49-52ef-8e7a-bc7ee9044ec4', '8a04d886-b236-5348-b057-4e28c161f79f', '98d8df69-4e8e-5a16-8105-3ea6d1a1a687', '6dfaccdd-2d58-5262-8c1d-1faae63761ce', '1d7deb01-37ea-5ab4-91f4-d0d3f0f6c007', 'a88e4106-7d10-51d0-ae53-2dd8e1ec840d', 'e7f30067-08f4-5e60-b7fc-e7e414c60673', 'c658f569-6721-5cc1-bc2e-13c9c8ce6880', 'a420e721-78ec-5121-bf37-770bcd7bc80a', 'ca89af1f-c550-5db6-bfbf-cea35867b815', '43b98574-821d-5687-a778-94709bb3a30d', '1453f264-dc94-55d2-9f0f-da1633668a9b', '66f66678-aa40-5715-bbec-5642b7252b0d', '6a17cbfa-3279-5b7b-946e-d582b126a2ad', 'b2c7de9b-76a7-5bb6-95de-5a093d5da335', 'a048d270-4714-5d90-ac88-eefc9770c604', 'f95d629c-3e5a-5a64-bba5-60cbd0b230f6', '86054d5b-7f07-5f4a-89b2-7c4cbce8ca9c', '976b50b0-d2af-57bb-b99c-a0316e576e9a', '0dd3bb3f-d4e6-5e3a-88b0-069c008a9329', '77ccc329-d163-5e46-91a8-d78e7b84ccb5', 'eecc9f5f-c705-599d-8b51-15a59d6ec582', '7ede8f06-9c17-5326-8706-3e885b62d185', 'c0ddb519-87f6-50ea-87b8-510f98f6fed6', '216f2521-9cc3-5395-b0c5-03e1e9d5d93a', '113aba68-925b-5728-9e46-a8c45bcf55e0', 'bcbdec32-5b32-558b-acfa-491034e51ff5', '1a50006d-8386-5944-910c-289626e8a87d', '54cca38e-4df0-5f42-8a59-44c14fb892ee', '82d6b241-e096-5ddf-9175-b9484fc6a67c', 'f7cd261c-59a8-5b2d-bbc4-dd390a865eed', '31f4a24f-a032-5825-9739-332a085ce95d', '5b9a7e3d-a3ee-5d3e-bd54-8a61b24d224b');

insert into public.player_sports (player_id, sport_id, skill)
select v.id, 'padel', v.skill from (values
  ('837cbe37-00da-5e75-acaa-b88c595ae992'::uuid, 1),
  ('bd79ddb7-b222-5399-b430-6245d4aefbd1'::uuid, 4),
  ('9bcfbcd5-e163-556b-88d8-757c18296958'::uuid, 3),
  ('daccb116-85a7-51d6-af94-e0662907f3f9'::uuid, 3),
  ('89ef2054-955d-5be6-a0bf-07ec5cd0a775'::uuid, 3),
  ('320674b6-3279-5409-922f-489d164ea63b'::uuid, 4),
  ('83d65a85-8a1e-59b1-8692-d9d89a1addae'::uuid, 3),
  ('30532c9c-b0b1-5bcd-8fcb-c5fe4235c871'::uuid, 2),
  ('351c68e3-cec3-56c9-8a1c-c4296055510a'::uuid, 3),
  ('93b6dd93-5ac8-5b94-a5d3-2eec87ef7989'::uuid, 1),
  ('b417a3ed-f134-5851-a7f4-64b8e021e0f3'::uuid, 2),
  ('4e62d5d8-d0d4-573d-bb91-c508c481e4d4'::uuid, 3),
  ('3349c656-66cd-55d1-b365-190a4b34aa01'::uuid, 2),
  ('ae133f99-6dd1-5730-80ee-73d71f5fc7e3'::uuid, 1),
  ('876ff89e-9e49-52ef-8e7a-bc7ee9044ec4'::uuid, 1),
  ('98d8df69-4e8e-5a16-8105-3ea6d1a1a687'::uuid, 3),
  ('6dfaccdd-2d58-5262-8c1d-1faae63761ce'::uuid, 1),
  ('1d7deb01-37ea-5ab4-91f4-d0d3f0f6c007'::uuid, 1),
  ('a420e721-78ec-5121-bf37-770bcd7bc80a'::uuid, 1),
  ('ca89af1f-c550-5db6-bfbf-cea35867b815'::uuid, 2),
  ('43b98574-821d-5687-a778-94709bb3a30d'::uuid, 1),
  ('1453f264-dc94-55d2-9f0f-da1633668a9b'::uuid, 3),
  ('a048d270-4714-5d90-ac88-eefc9770c604'::uuid, 2),
  ('86054d5b-7f07-5f4a-89b2-7c4cbce8ca9c'::uuid, 4),
  ('976b50b0-d2af-57bb-b99c-a0316e576e9a'::uuid, 2),
  ('eecc9f5f-c705-599d-8b51-15a59d6ec582'::uuid, 2),
  ('7ede8f06-9c17-5326-8706-3e885b62d185'::uuid, 2),
  ('c0ddb519-87f6-50ea-87b8-510f98f6fed6'::uuid, 2),
  ('216f2521-9cc3-5395-b0c5-03e1e9d5d93a'::uuid, 1),
  ('1a50006d-8386-5944-910c-289626e8a87d'::uuid, 2),
  ('54cca38e-4df0-5f42-8a59-44c14fb892ee'::uuid, 3),
  ('82d6b241-e096-5ddf-9175-b9484fc6a67c'::uuid, 1)
) as v(id, skill)
join public.players p on p.id = v.id
on conflict do nothing;

insert into public.courts (id, venue_id, sport_id, name, price_pence, active)
select 'v01-padel-1', 'v01', 'padel', 'Padel Court 1', 2400, true where exists (select 1 from public.venues where id = 'v01')
on conflict do nothing;

insert into public.courts (id, venue_id, sport_id, name, price_pence, active)
select 'v01-padel-2', 'v01', 'padel', 'Padel Court 2', 2400, true where exists (select 1 from public.venues where id = 'v01')
on conflict do nothing;

insert into public.availability (id, court_id, weekday, start_hour, end_hour)
select 'v01-padel-1-mon', 'v01-padel-1', 1, 9, 22 where exists (select 1 from public.courts where id = 'v01-padel-1')
on conflict do nothing;

insert into public.availability (id, court_id, weekday, start_hour, end_hour)
select 'v01-padel-1-tue', 'v01-padel-1', 2, 9, 22 where exists (select 1 from public.courts where id = 'v01-padel-1')
on conflict do nothing;

insert into public.availability (id, court_id, weekday, start_hour, end_hour)
select 'v01-padel-1-wed', 'v01-padel-1', 3, 9, 22 where exists (select 1 from public.courts where id = 'v01-padel-1')
on conflict do nothing;

insert into public.availability (id, court_id, weekday, start_hour, end_hour)
select 'v01-padel-1-thu', 'v01-padel-1', 4, 9, 22 where exists (select 1 from public.courts where id = 'v01-padel-1')
on conflict do nothing;

insert into public.availability (id, court_id, weekday, start_hour, end_hour)
select 'v01-padel-1-fri', 'v01-padel-1', 5, 9, 22 where exists (select 1 from public.courts where id = 'v01-padel-1')
on conflict do nothing;

insert into public.availability (id, court_id, weekday, start_hour, end_hour)
select 'v01-padel-1-sat', 'v01-padel-1', 6, 9, 22 where exists (select 1 from public.courts where id = 'v01-padel-1')
on conflict do nothing;

insert into public.availability (id, court_id, weekday, start_hour, end_hour)
select 'v01-padel-1-sun', 'v01-padel-1', 0, 9, 22 where exists (select 1 from public.courts where id = 'v01-padel-1')
on conflict do nothing;

insert into public.availability (id, court_id, weekday, start_hour, end_hour)
select 'v01-padel-2-mon', 'v01-padel-2', 1, 9, 22 where exists (select 1 from public.courts where id = 'v01-padel-2')
on conflict do nothing;

insert into public.availability (id, court_id, weekday, start_hour, end_hour)
select 'v01-padel-2-tue', 'v01-padel-2', 2, 9, 22 where exists (select 1 from public.courts where id = 'v01-padel-2')
on conflict do nothing;

insert into public.availability (id, court_id, weekday, start_hour, end_hour)
select 'v01-padel-2-wed', 'v01-padel-2', 3, 9, 22 where exists (select 1 from public.courts where id = 'v01-padel-2')
on conflict do nothing;

insert into public.availability (id, court_id, weekday, start_hour, end_hour)
select 'v01-padel-2-thu', 'v01-padel-2', 4, 9, 22 where exists (select 1 from public.courts where id = 'v01-padel-2')
on conflict do nothing;

insert into public.availability (id, court_id, weekday, start_hour, end_hour)
select 'v01-padel-2-fri', 'v01-padel-2', 5, 9, 22 where exists (select 1 from public.courts where id = 'v01-padel-2')
on conflict do nothing;

insert into public.availability (id, court_id, weekday, start_hour, end_hour)
select 'v01-padel-2-sat', 'v01-padel-2', 6, 9, 22 where exists (select 1 from public.courts where id = 'v01-padel-2')
on conflict do nothing;

insert into public.availability (id, court_id, weekday, start_hour, end_hour)
select 'v01-padel-2-sun', 'v01-padel-2', 0, 9, 22 where exists (select 1 from public.courts where id = 'v01-padel-2')
on conflict do nothing;

insert into public.staff (id, venue_id, name, role, sport_id)
select 'v01-host', 'v01', 'Priya Nair', 'coach', 'padel' where exists (select 1 from public.venues where id = 'v01')
on conflict do nothing;

insert into public.staff (id, venue_id, name, role, sport_id)
select 'v08-host', 'v08', 'Grace Okafor', 'coach', 'padel' where exists (select 1 from public.venues where id = 'v08')
on conflict do nothing;

insert into public.events (id, venue_id, sport_id, staff_id, title, social, min_skill, max_skill, start_hour, capacity, price_pence, status, women_only, event_date)
select 'w01', 'v01', 'padel', 'v01-host', 'First Game: never played before', 'casual', 1, 3, 18, 4, 900, 'scheduled', true, current_date + 2 where exists (select 1 from public.staff where id = 'v01-host')
on conflict do nothing;

insert into public.events (id, venue_id, sport_id, staff_id, title, social, min_skill, max_skill, start_hour, capacity, price_pence, status, women_only, event_date)
select 'w02', 'v08', 'padel', 'v08-host', 'Play and Chat: beginner four', 'balanced', 1, 3, 19, 4, 1000, 'scheduled', true, current_date + 3 where exists (select 1 from public.staff where id = 'v08-host')
on conflict do nothing;

insert into public.events (id, venue_id, sport_id, staff_id, title, social, min_skill, max_skill, start_hour, capacity, price_pence, status, women_only, event_date)
select 'w03', 'v01', 'padel', 'v01-host', 'Build Your Game: coached four', 'competitive', 1, 3, 10, 4, 1200, 'scheduled', true, current_date + 5 where exists (select 1 from public.staff where id = 'v01-host')
on conflict do nothing;

insert into public.events (id, venue_id, sport_id, staff_id, title, social, min_skill, max_skill, start_hour, capacity, price_pence, status, women_only, event_date)
select 'w04', 'v08', 'padel', 'v08-host', 'First Game: never played before', 'casual', 1, 3, 18, 4, 900, 'scheduled', true, current_date + 6 where exists (select 1 from public.staff where id = 'v08-host')
on conflict do nothing;

insert into public.events (id, venue_id, sport_id, staff_id, title, social, min_skill, max_skill, start_hour, capacity, price_pence, status, women_only, event_date)
select 'w05', 'v01', 'padel', 'v01-host', 'Play and Chat: beginner four', 'balanced', 1, 3, 19, 4, 1000, 'scheduled', true, current_date + 9 where exists (select 1 from public.staff where id = 'v01-host')
on conflict do nothing;

insert into public.events (id, venue_id, sport_id, staff_id, title, social, min_skill, max_skill, start_hour, capacity, price_pence, status, women_only, event_date)
select 'w06', 'v08', 'padel', 'v08-host', 'Build Your Game: coached four', 'competitive', 1, 3, 10, 4, 1200, 'scheduled', true, current_date + 10 where exists (select 1 from public.staff where id = 'v08-host')
on conflict do nothing;

insert into public.events (id, venue_id, sport_id, staff_id, title, social, min_skill, max_skill, start_hour, capacity, price_pence, status, women_only, event_date)
select 'w07', 'v01', 'padel', 'v01-host', 'First Game: never played before', 'casual', 1, 3, 18, 4, 900, 'scheduled', true, current_date + 13 where exists (select 1 from public.staff where id = 'v01-host')
on conflict do nothing;

insert into public.events (id, venue_id, sport_id, staff_id, title, social, min_skill, max_skill, start_hour, capacity, price_pence, status, women_only, event_date)
select 'w08', 'v08', 'padel', 'v08-host', 'Play and Chat: beginner four', 'balanced', 1, 3, 19, 4, 1000, 'scheduled', true, current_date + 16 where exists (select 1 from public.staff where id = 'v08-host')
on conflict do nothing;

insert into public.events (id, venue_id, sport_id, staff_id, title, social, min_skill, max_skill, start_hour, capacity, price_pence, status, women_only, event_date)
select 'w09', 'v01', 'padel', 'v01-host', 'Build Your Game: coached four', 'competitive', 1, 3, 10, 4, 1200, 'scheduled', true, current_date + 20 where exists (select 1 from public.staff where id = 'v01-host')
on conflict do nothing;

insert into public.events (id, venue_id, sport_id, staff_id, title, social, min_skill, max_skill, start_hour, capacity, price_pence, status, women_only, event_date)
select 'w10', 'v08', 'padel', 'v08-host', 'First Game: never played before', 'casual', 1, 3, 18, 4, 900, 'scheduled', true, current_date + 23 where exists (select 1 from public.staff where id = 'v08-host')
on conflict do nothing;

insert into public.events (id, venue_id, sport_id, staff_id, title, social, min_skill, max_skill, start_hour, capacity, price_pence, status, women_only, event_date)
select 'w11', 'v01', 'padel', 'v01-host', 'Play and Chat: beginner four', 'balanced', 1, 3, 19, 4, 1000, 'scheduled', true, current_date + 27 where exists (select 1 from public.staff where id = 'v01-host')
on conflict do nothing;

insert into public.events (id, venue_id, sport_id, staff_id, title, social, min_skill, max_skill, start_hour, capacity, price_pence, status, women_only, event_date)
select 'w12', 'v08', 'padel', 'v08-host', 'Build Your Game: coached four', 'competitive', 1, 3, 10, 4, 1200, 'scheduled', true, current_date + 34 where exists (select 1 from public.staff where id = 'v08-host')
on conflict do nothing;

insert into public.event_signups (id, event_id, player_id)
select 'wg001', 'w01', 'ca89af1f-c550-5db6-bfbf-cea35867b815'::uuid where exists (select 1 from public.events where id = 'w01') and exists (select 1 from public.players where id = 'ca89af1f-c550-5db6-bfbf-cea35867b815'::uuid)
on conflict do nothing;

insert into public.event_signups (id, event_id, player_id)
select 'wg002', 'w01', 'a420e721-78ec-5121-bf37-770bcd7bc80a'::uuid where exists (select 1 from public.events where id = 'w01') and exists (select 1 from public.players where id = 'a420e721-78ec-5121-bf37-770bcd7bc80a'::uuid)
on conflict do nothing;

insert into public.event_signups (id, event_id, player_id)
select 'wg003', 'w02', 'a048d270-4714-5d90-ac88-eefc9770c604'::uuid where exists (select 1 from public.events where id = 'w02') and exists (select 1 from public.players where id = 'a048d270-4714-5d90-ac88-eefc9770c604'::uuid)
on conflict do nothing;

insert into public.event_signups (id, event_id, player_id)
select 'wg004', 'w02', '6dfaccdd-2d58-5262-8c1d-1faae63761ce'::uuid where exists (select 1 from public.events where id = 'w02') and exists (select 1 from public.players where id = '6dfaccdd-2d58-5262-8c1d-1faae63761ce'::uuid)
on conflict do nothing;

insert into public.event_signups (id, event_id, player_id)
select 'wg005', 'w02', '89ef2054-955d-5be6-a0bf-07ec5cd0a775'::uuid where exists (select 1 from public.events where id = 'w02') and exists (select 1 from public.players where id = '89ef2054-955d-5be6-a0bf-07ec5cd0a775'::uuid)
on conflict do nothing;

insert into public.event_signups (id, event_id, player_id)
select 'wg006', 'w03', '351c68e3-cec3-56c9-8a1c-c4296055510a'::uuid where exists (select 1 from public.events where id = 'w03') and exists (select 1 from public.players where id = '351c68e3-cec3-56c9-8a1c-c4296055510a'::uuid)
on conflict do nothing;

insert into public.event_signups (id, event_id, player_id)
select 'wg007', 'w04', 'ca89af1f-c550-5db6-bfbf-cea35867b815'::uuid where exists (select 1 from public.events where id = 'w04') and exists (select 1 from public.players where id = 'ca89af1f-c550-5db6-bfbf-cea35867b815'::uuid)
on conflict do nothing;

insert into public.event_signups (id, event_id, player_id)
select 'wg008', 'w04', 'daccb116-85a7-51d6-af94-e0662907f3f9'::uuid where exists (select 1 from public.events where id = 'w04') and exists (select 1 from public.players where id = 'daccb116-85a7-51d6-af94-e0662907f3f9'::uuid)
on conflict do nothing;

insert into public.event_signups (id, event_id, player_id)
select 'wg009', 'w04', '93b6dd93-5ac8-5b94-a5d3-2eec87ef7989'::uuid where exists (select 1 from public.events where id = 'w04') and exists (select 1 from public.players where id = '93b6dd93-5ac8-5b94-a5d3-2eec87ef7989'::uuid)
on conflict do nothing;

insert into public.event_signups (id, event_id, player_id)
select 'wg010', 'w06', 'daccb116-85a7-51d6-af94-e0662907f3f9'::uuid where exists (select 1 from public.events where id = 'w06') and exists (select 1 from public.players where id = 'daccb116-85a7-51d6-af94-e0662907f3f9'::uuid)
on conflict do nothing;

insert into public.event_signups (id, event_id, player_id)
select 'wg011', 'w06', 'c0ddb519-87f6-50ea-87b8-510f98f6fed6'::uuid where exists (select 1 from public.events where id = 'w06') and exists (select 1 from public.players where id = 'c0ddb519-87f6-50ea-87b8-510f98f6fed6'::uuid)
on conflict do nothing;

insert into public.event_signups (id, event_id, player_id)
select 'wg012', 'w07', 'a048d270-4714-5d90-ac88-eefc9770c604'::uuid where exists (select 1 from public.events where id = 'w07') and exists (select 1 from public.players where id = 'a048d270-4714-5d90-ac88-eefc9770c604'::uuid)
on conflict do nothing;

insert into public.event_signups (id, event_id, player_id)
select 'wg013', 'w07', '9bcfbcd5-e163-556b-88d8-757c18296958'::uuid where exists (select 1 from public.events where id = 'w07') and exists (select 1 from public.players where id = '9bcfbcd5-e163-556b-88d8-757c18296958'::uuid)
on conflict do nothing;

insert into public.event_signups (id, event_id, player_id)
select 'wg014', 'w07', 'ae133f99-6dd1-5730-80ee-73d71f5fc7e3'::uuid where exists (select 1 from public.events where id = 'w07') and exists (select 1 from public.players where id = 'ae133f99-6dd1-5730-80ee-73d71f5fc7e3'::uuid)
on conflict do nothing;

insert into public.event_signups (id, event_id, player_id)
select 'wg015', 'w07', '82d6b241-e096-5ddf-9175-b9484fc6a67c'::uuid where exists (select 1 from public.events where id = 'w07') and exists (select 1 from public.players where id = '82d6b241-e096-5ddf-9175-b9484fc6a67c'::uuid)
on conflict do nothing;

insert into public.event_signups (id, event_id, player_id)
select 'wg016', 'w08', '83d65a85-8a1e-59b1-8692-d9d89a1addae'::uuid where exists (select 1 from public.events where id = 'w08') and exists (select 1 from public.players where id = '83d65a85-8a1e-59b1-8692-d9d89a1addae'::uuid)
on conflict do nothing;

insert into public.event_signups (id, event_id, player_id)
select 'wg017', 'w09', 'b417a3ed-f134-5851-a7f4-64b8e021e0f3'::uuid where exists (select 1 from public.events where id = 'w09') and exists (select 1 from public.players where id = 'b417a3ed-f134-5851-a7f4-64b8e021e0f3'::uuid)
on conflict do nothing;

insert into public.event_signups (id, event_id, player_id)
select 'wg018', 'w09', '351c68e3-cec3-56c9-8a1c-c4296055510a'::uuid where exists (select 1 from public.events where id = 'w09') and exists (select 1 from public.players where id = '351c68e3-cec3-56c9-8a1c-c4296055510a'::uuid)
on conflict do nothing;

insert into public.event_signups (id, event_id, player_id)
select 'wg019', 'w10', '3349c656-66cd-55d1-b365-190a4b34aa01'::uuid where exists (select 1 from public.events where id = 'w10') and exists (select 1 from public.players where id = '3349c656-66cd-55d1-b365-190a4b34aa01'::uuid)
on conflict do nothing;

insert into public.event_signups (id, event_id, player_id)
select 'wg020', 'w10', '976b50b0-d2af-57bb-b99c-a0316e576e9a'::uuid where exists (select 1 from public.events where id = 'w10') and exists (select 1 from public.players where id = '976b50b0-d2af-57bb-b99c-a0316e576e9a'::uuid)
on conflict do nothing;

insert into public.event_signups (id, event_id, player_id)
select 'wg021', 'w10', '4e62d5d8-d0d4-573d-bb91-c508c481e4d4'::uuid where exists (select 1 from public.events where id = 'w10') and exists (select 1 from public.players where id = '4e62d5d8-d0d4-573d-bb91-c508c481e4d4'::uuid)
on conflict do nothing;

insert into public.event_signups (id, event_id, player_id)
select 'wg022', 'w12', 'ca89af1f-c550-5db6-bfbf-cea35867b815'::uuid where exists (select 1 from public.events where id = 'w12') and exists (select 1 from public.players where id = 'ca89af1f-c550-5db6-bfbf-cea35867b815'::uuid)
on conflict do nothing;

insert into public.payments (id, player_id, venue_id, signup_id, amount_pence, reference)
select 'pay-' || s.id, s.player_id, e.venue_id, s.id, e.price_pence, 'FL-SEED-' || upper(s.id)
from public.event_signups s join public.events e on e.id = s.event_id
where s.id like 'wg%'
on conflict do nothing;

do $$ begin
  if to_regclass('public.notifications') is not null then
    delete from public.notifications where created_at = now();
  end if;
end $$;

commit;
