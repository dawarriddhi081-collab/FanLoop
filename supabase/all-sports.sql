-- Fan Loop for women, in every sport. Run once in the Supabase SQL editor, after safety.sql.
-- Safe to run again. No account, venue, booking or sign-up is removed.
--
-- Players must confirm they are women aged 18 or over (self-declared). Every session is a hosted
-- women's session. Venue accounts are unchanged.

-- ---------------------------------------------------------------- confirming

create or replace function public.confirm_woman() returns void
language plpgsql security definer set search_path = public as $$
begin
  update players set woman_confirmed = true where id = auth.uid() and age >= 18;
  if not found then
    raise exception 'Complete your player profile first';
  end if;
end $$;

-- The same as before, but a player must confirm she is a woman to save a profile.
create or replace function public.save_player_profile(p jsonb) returns void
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
  if coalesce(p ->> 'woman', '') <> 'true'
     and not exists (select 1 from players where id = auth.uid() and woman_confirmed) then
    raise exception 'Fan Loop is for women. Please confirm to continue.';
  end if;
  if (select count(*) from jsonb_object_keys(p -> 'sports')) = 0 then
    raise exception 'Choose at least one sport';
  end if;

  update accounts set full_name = v_name where id = auth.uid();

  insert into players (id, age, area, confidence, social_preference, preferred_days, preferred_times, woman_confirmed)
  values (auth.uid(), (p ->> 'age')::int, left(p ->> 'area', 60), (p ->> 'confidence')::int, p ->> 'social',
          array(select jsonb_array_elements_text(p -> 'days')),
          array(select jsonb_array_elements_text(p -> 'times')), true)
  on conflict (id) do update set
    age = excluded.age, area = excluded.area, confidence = excluded.confidence,
    social_preference = excluded.social_preference,
    preferred_days = excluded.preferred_days, preferred_times = excluded.preferred_times,
    woman_confirmed = true;

  delete from player_sports where player_id = auth.uid();
  insert into player_sports (player_id, sport_id, skill)
  select auth.uid(), key, value::int from jsonb_each_text(p -> 'sports');
end $$;

create or replace function public.is_confirmed(p_id uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from players where id = p_id and woman_confirmed)
$$;

-- No booking or invite without confirming. (Sign-ups are checked by womens_signup_check.)
create or replace function public.check_woman_booking() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if not is_confirmed(new.player_id) then
    raise exception 'Fan Loop is for women. Please confirm in the app first.';
  end if;
  return new;
end $$;
drop trigger if exists woman_check on public.bookings;
create trigger woman_check before insert on public.bookings
  for each row execute function public.check_woman_booking();

create or replace function public.check_woman_request() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if not is_confirmed(new.from_id) or not is_confirmed(new.to_id) then
    raise exception 'You can only invite women who have joined Fan Loop';
  end if;
  return new;
end $$;
drop trigger if exists woman_check on public.play_requests;
create trigger woman_check before insert on public.play_requests
  for each row execute function public.check_woman_request();

-- ---------------------------------------------------------------- every session is a women's session

alter table public.events alter column women_only set default true;
update public.events set women_only = true where not women_only;

create or replace function public.check_womens_event() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  new.women_only := true;
  if new.staff_id is null then
    raise exception 'A session must have a named host';
  end if;
  return new;
end $$;
drop trigger if exists womens_event_check on public.events;
create trigger womens_event_check before insert on public.events
  for each row execute function public.check_womens_event();

create or replace function public.check_womens_signup() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if not is_confirmed(new.player_id) then
    raise exception 'Fan Loop is for women. Please confirm in the app first.';
  end if;
  return new;
end $$;

-- Joining a session in a sport that is new to you adds it to your profile at level 1.
create or replace function public.add_session_sport() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  insert into player_sports (player_id, sport_id, skill)
  select new.player_id, e.sport_id, 1 from events e where e.id = new.event_id
  on conflict do nothing;
  return new;
end $$;
drop trigger if exists add_sport on public.event_signups;
create trigger add_sport after insert on public.event_signups
  for each row execute function public.add_session_sport();

-- ---------------------------------------------------------------- one way of matching

-- Confidence 40%, social preference 35%, experience 25%, in every sport.
-- Keep in step with groupScore() in docs/js/matching.js.
create or replace function public.fit_score(c1 int, c2 int, s1 text, s2 text, e1 int, e2 int) returns int
language sql immutable set search_path = public as $$
  select round(
      40 * (1 - abs(c1 - c2) / 4.0)
    + 35 * (case when s1 = s2 then 1.0 when 'balanced' in (s1, s2) then 0.5 else 0.0 end)
    + 25 * greatest(0.0, 1 - abs(e1 - e2) / 2.0))::int
$$;

create or replace function public.get_matches(p_sport text)
returns table (player_id uuid, name text, age int, area text, skill int, confidence int,
               social text, days text[], times text[], score int, request_status text)
language sql stable security definer set search_path = public as $$
  with mine as (
    select p.*, ps.skill from players p
    join player_sports ps on ps.player_id = p.id and ps.sport_id = p_sport
    where p.id = auth.uid() and p.woman_confirmed
  )
  select p.id, short_name(a.full_name), p.age, p.area, ps.skill, p.confidence,
    p.social_preference, p.preferred_days, p.preferred_times,
    fit_score(m.confidence, p.confidence, m.social_preference, p.social_preference, m.skill, ps.skill),
    (select r.status from play_requests r
     where r.sport_id = p_sport
       and ((r.from_id = m.id and r.to_id = p.id) or (r.from_id = p.id and r.to_id = m.id)))
  from mine m
  join player_sports ps on ps.sport_id = p_sport and ps.player_id <> m.id
  join players p on p.id = ps.player_id and p.woman_confirmed
  join accounts a on a.id = p.id
  where not is_blocked(m.id, p.id)
  order by 10 desc,
    (select count(*) from unnest(p.preferred_days) d where d = any (m.preferred_days))
    + (select count(*) from unnest(p.preferred_times) t where t = any (m.preferred_times)) desc,
    2
  limit 30
$$;

-- Who is in each upcoming session, in every sport. Before you join: experience and your fit with the
-- group only. After you join: first name and initial.
create or replace function public.womens_groups()
returns table (event_id text, player_id uuid, is_me boolean, name text, experience int, confidence int,
               social text, score int, request_status text, unavailable boolean, i_blocked boolean)
language sql stable security definer set search_path = public as $$
  with mine as (
    select * from players where id = auth.uid() and woman_confirmed
  ),
  members as (
    select s.event_id, e.sport_id, s.created_at, p.id, p.id = m.id as is_me, a.full_name,
      coalesce(theirs.skill, 1) as skill, p.confidence, p.social_preference, m.id as my_id,
      exists (select 1 from event_signups x
              where x.event_id = e.id and x.player_id = m.id and x.status = 'confirmed') as joined,
      is_blocked(m.id, p.id) as blocked,
      exists (select 1 from blocks b where b.blocker_id = m.id and b.blocked_id = p.id) as mine_block,
      case when p.id <> m.id then
        fit_score(m.confidence, p.confidence, m.social_preference, p.social_preference,
                  coalesce(my.skill, 1), coalesce(theirs.skill, 1)) end as fit
    from mine m
    join events e on e.women_only and e.status = 'scheduled' and e.event_date >= uk_now()::date
    join venues v on v.id = e.venue_id and v.approved
    join event_signups s on s.event_id = e.id and s.status = 'confirmed'
    join players p on p.id = s.player_id and p.woman_confirmed
    join accounts a on a.id = p.id
    left join player_sports theirs on theirs.player_id = p.id and theirs.sport_id = e.sport_id
    left join player_sports my on my.player_id = m.id and my.sport_id = e.sport_id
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
       where r.sport_id = s.sport_id
         and ((r.from_id = s.my_id and r.to_id = s.id) or (r.from_id = s.id and r.to_id = s.my_id))) end,
    s.blocked and not s.joined,
    s.mine_block
  from shown s
  order by s.created_at, 5
$$;

-- ---------------------------------------------------------------- who may call what

revoke execute on function public.confirm_woman(), public.save_player_profile(jsonb), public.is_confirmed(uuid),
  public.check_woman_booking(), public.check_woman_request(), public.check_womens_event(),
  public.check_womens_signup(), public.add_session_sport(), public.fit_score(int, int, text, text, int, int),
  public.get_matches(text), public.womens_groups() from public, anon, authenticated;
grant execute on function public.confirm_woman(), public.save_player_profile(jsonb), public.get_matches(text),
  public.womens_groups() to authenticated;

-- ---------------------------------------------------------------- demo data (generated by scripts/all_sports.py)

begin;

update public.accounts set full_name = 'Aisha Wood' where id = 'b6800140-efbc-596d-b6dc-09b9b81f3f2a' and full_name = 'Daniel Wood';
update public.accounts set full_name = 'Amelia Clarke' where id = '928744d6-8048-5850-a9b8-aae191a49d08' and full_name = 'Wasim Clarke';
update public.accounts set full_name = 'Anika Khan' where id = 'b1708d15-8529-512b-9245-81016097756b' and full_name = 'Joel Khan';
update public.accounts set full_name = 'Divya Hussain' where id = '08aa3c63-99f9-570f-8b25-24e27fafb4ca' and full_name = 'Ethan Hussain';
update public.accounts set full_name = 'Elena Li' where id = '22f915dd-fa13-5062-8774-91238e131fe1' and full_name = 'Finn Li';
update public.accounts set full_name = 'Freya Wright' where id = '7aeb669f-f325-5a9d-b421-6a5a2295c9fb' and full_name = 'Leo Wright';
update public.accounts set full_name = 'Gita Lewis' where id = '672cdf35-bf5a-5f5a-9c3a-600a6a3a9782' and full_name = 'Kai Lewis';
update public.accounts set full_name = 'Hana Chen' where id = '8a911bca-5c7d-560b-ae2e-f3a19957cdea' and full_name = 'Ibrahim Chen';
update public.accounts set full_name = 'Holly Hussain' where id = '1ce8def6-d9de-5b5a-9896-6a6d721fd14c' and full_name = 'Yusuf Hussain';
update public.accounts set full_name = 'Ines Reid' where id = 'cc67a1e6-bac6-5ef8-af04-037d90a12b72' and full_name = 'Yuto Reid';
update public.accounts set full_name = 'Isla Chen' where id = 'd8ef9aac-1eb8-5f24-8341-aa0159d6a11e' and full_name = 'Aaron Chen';
update public.accounts set full_name = 'Jasmine Iyer' where id = '235ce17e-25d0-521d-abbc-c09df1ad2f7b' and full_name = 'Ben Iyer';
update public.accounts set full_name = 'Kavya Campbell' where id = '11eff07a-f3b5-5007-b2ed-fddac8fe1318' and full_name = 'Theo Campbell';
update public.accounts set full_name = 'Layla Wood' where id = '3458affb-8e12-5c92-8a4d-2b5b8572e0b3' and full_name = 'Mohammed Wood';
update public.accounts set full_name = 'Lucy Okafor' where id = '39b5f4a6-fa34-58ac-9bfe-76b5b7afc649' and full_name = 'Umar Okafor';
update public.accounts set full_name = 'Meera Hussain' where id = 'e1649983-92e6-5b22-9376-dce2458b5e8e' and full_name = 'Elliot Hussain';
update public.accounts set full_name = 'Nadia Williams' where id = 'c47bd486-90fe-5572-85fe-92af46a34931' and full_name = 'Peter Williams';
update public.accounts set full_name = 'Rosa Walker' where id = 'd0364c93-fbe2-5a94-9535-aa6bd58c0cce' and full_name = 'Rohan Walker';
update public.accounts set full_name = 'Ruby Iyer' where id = '8e40f441-2794-5937-8e4e-cb6be0fd0758' and full_name = 'Gabriel Iyer';
update public.accounts set full_name = 'Sienna Cooper' where id = '743366d2-e1d8-5b06-ade6-62ef2fc73114' and full_name = 'Liam Cooper';
update public.accounts set full_name = 'Tess Taylor' where id = '6fe12c9f-c444-5565-a26f-79a201a456af' and full_name = 'Zain Taylor';
update public.accounts set full_name = 'Uma Clarke' where id = 'da626764-eacf-5857-bc64-209002152a32' and full_name = 'Patrick Clarke';
update public.accounts set full_name = 'Valentina Chen' where id = 'd2a414cb-06b5-5fe6-9e59-f5fd05fb762d' and full_name = 'Femi Chen';
update public.accounts set full_name = 'Violet Nowak' where id = '1f863286-8f66-5f25-b571-8f6f71f8a220' and full_name = 'Tariq Nowak';
update public.accounts set full_name = 'Zara Sharma' where id = 'a468f2c5-47b2-5eed-ad29-fecb8986ea6c' and full_name = 'Sunil Sharma';
update public.accounts set full_name = 'Amelia Khan' where id = 'e17e5232-9ecc-5926-acf2-9aa63f1b7f36' and full_name = 'Vikram Khan';
update public.accounts set full_name = 'Amelia Brown' where id = '5c130aca-9284-5e45-beb6-cf8159eb00bf' and full_name = 'Marcus Brown';
update public.accounts set full_name = 'Carmen Rossi' where id = '70165399-b26e-5c48-bf50-eb044bf4b6f5' and full_name = 'Callum Rossi';
update public.accounts set full_name = 'Chloe Nguyen' where id = 'f1a176b2-6d1b-52c7-9692-2474c3adc5be' and full_name = 'Isaac Nguyen';
update public.accounts set full_name = 'Dina Brown' where id = '5b3847c3-20e6-569b-b551-7787c91ea69e' and full_name = 'Victor Brown';
update public.accounts set full_name = 'Farah Wilson' where id = 'c35d1b1d-b552-5dfc-9b0c-231c1091e0d2' and full_name = 'Jack Wilson';
update public.accounts set full_name = 'Gita Smith' where id = 'e2fa48e6-95b1-5b5b-bd0e-8981bf8554ef' and full_name = 'Sam Smith';
update public.accounts set full_name = 'Grace Foster' where id = '7ebdbe30-d783-59a6-afa9-9cc93d8e08f9' and full_name = 'Chen Foster';
update public.accounts set full_name = 'Hana Nguyen' where id = 'bd59f524-2326-538f-a89f-7cbaf246c753' and full_name = 'Will Nguyen';
update public.accounts set full_name = 'Imogen Campbell' where id = 'e0b925bb-1d4b-5c53-a9db-e3ed4881e810' and full_name = 'Zack Campbell';
update public.accounts set full_name = 'Isla Kelly' where id = 'bd844a1d-f44d-51ca-9380-7ebbe68bb897' and full_name = 'Xander Kelly';
update public.accounts set full_name = 'Jasmine Mensah' where id = '3f9665af-9708-5878-9f16-110e33c2eae0' and full_name = 'Wei Mensah';
update public.accounts set full_name = 'Jia Thomas' where id = '07240ead-8b24-5c4a-b355-13819ea6b307' and full_name = 'Quinn Thomas';
update public.accounts set full_name = 'Keira Okafor' where id = 'e1c5088c-93ca-5ff2-bfe1-6623ca34bd90' and full_name = 'Noah Okafor';
update public.accounts set full_name = 'Layla Campbell' where id = 'e3cfbee8-6faa-58d4-b67a-53b7d90a3229' and full_name = 'Mateo Campbell';
update public.accounts set full_name = 'Meera Garcia' where id = 'd210cd4a-ef53-5397-a7e1-0b1ff33bcb6e' and full_name = 'Arjun Garcia';
update public.accounts set full_name = 'Pooja Nguyen' where id = '89d75696-3e7f-532f-a655-f40926114bc7' and full_name = 'Oscar Nguyen';
update public.accounts set full_name = 'Ruby Rossi' where id = '15e1f1d5-bdd4-5323-98bc-187e641fbaba' and full_name = 'Dylan Rossi';
update public.accounts set full_name = 'Tess Morgan' where id = 'b23fd5f0-24ac-5a40-b9f7-3b1947a579de' and full_name = 'Kofi Morgan';
update public.accounts set full_name = 'Uma Wood' where id = 'd312a139-9056-5b07-a802-92ea9af8c0eb' and full_name = 'Bilal Wood';
update public.accounts set full_name = 'Wren Campbell' where id = '7ed006a3-5bda-557c-89b7-cbdea41f451a' and full_name = 'Nathan Campbell';
update public.accounts set full_name = 'Yara Roberts' where id = 'a9f79b60-506b-55e1-a246-79edd7340f6e' and full_name = 'Oliver Roberts';
update public.accounts set full_name = 'Yasmin Evans' where id = 'b0dfe3e1-a3bd-5f18-a04e-278452361620' and full_name = 'George Evans';
update public.accounts set full_name = 'Zara Rossi' where id = '7268aae7-15f7-5ec8-b24f-6267e34066a6' and full_name = 'Rhys Rossi';
update public.accounts set full_name = 'Zofia Harris' where id = '9c48efa8-a4e2-5006-8af2-8caa9e2e1a2c' and full_name = 'Hugo Harris';
update public.accounts set full_name = 'Amelia Kowalski' where id = 'f208c1ba-3e10-5ed5-8c87-16d16bce00e8' and full_name = 'Harry Kowalski';

update public.players set woman_confirmed = true where id in ('837cbe37-00da-5e75-acaa-b88c595ae992', 'b6800140-efbc-596d-b6dc-09b9b81f3f2a', '928744d6-8048-5850-a9b8-aae191a49d08', 'b1708d15-8529-512b-9245-81016097756b', 'bd79ddb7-b222-5399-b430-6245d4aefbd1', 'e9845d31-7bdd-5705-852f-191833ac359b', '9bcfbcd5-e163-556b-88d8-757c18296958', 'daccb116-85a7-51d6-af94-e0662907f3f9', '08aa3c63-99f9-570f-8b25-24e27fafb4ca', '22f915dd-fa13-5062-8774-91238e131fe1', 'd8c8af0d-6cf4-5dcc-bcfb-bdaecb59af90', '89ef2054-955d-5be6-a0bf-07ec5cd0a775', '7aeb669f-f325-5a9d-b421-6a5a2295c9fb', '672cdf35-bf5a-5f5a-9c3a-600a6a3a9782', '320674b6-3279-5409-922f-489d164ea63b', '8a911bca-5c7d-560b-ae2e-f3a19957cdea', '1ce8def6-d9de-5b5a-9896-6a6d721fd14c', '83d65a85-8a1e-59b1-8692-d9d89a1addae', 'cc67a1e6-bac6-5ef8-af04-037d90a12b72', 'd8ef9aac-1eb8-5f24-8341-aa0159d6a11e', '235ce17e-25d0-521d-abbc-c09df1ad2f7b', '30532c9c-b0b1-5bcd-8fcb-c5fe4235c871', '11eff07a-f3b5-5007-b2ed-fddac8fe1318', '351c68e3-cec3-56c9-8a1c-c4296055510a', '3458affb-8e12-5c92-8a4d-2b5b8572e0b3', '39b5f4a6-fa34-58ac-9bfe-76b5b7afc649', 'e1649983-92e6-5b22-9376-dce2458b5e8e', 'c47bd486-90fe-5572-85fe-92af46a34931', '93b6dd93-5ac8-5b94-a5d3-2eec87ef7989', 'b417a3ed-f134-5851-a7f4-64b8e021e0f3', '4e62d5d8-d0d4-573d-bb91-c508c481e4d4', '3349c656-66cd-55d1-b365-190a4b34aa01', 'ae133f99-6dd1-5730-80ee-73d71f5fc7e3', '876ff89e-9e49-52ef-8e7a-bc7ee9044ec4', 'd0364c93-fbe2-5a94-9535-aa6bd58c0cce', '8e40f441-2794-5937-8e4e-cb6be0fd0758', '743366d2-e1d8-5b06-ade6-62ef2fc73114', '8a04d886-b236-5348-b057-4e28c161f79f', '6fe12c9f-c444-5565-a26f-79a201a456af', '98d8df69-4e8e-5a16-8105-3ea6d1a1a687', 'da626764-eacf-5857-bc64-209002152a32', 'd2a414cb-06b5-5fe6-9e59-f5fd05fb762d', '1f863286-8f66-5f25-b571-8f6f71f8a220', '6dfaccdd-2d58-5262-8c1d-1faae63761ce', '1d7deb01-37ea-5ab4-91f4-d0d3f0f6c007', 'a88e4106-7d10-51d0-ae53-2dd8e1ec840d', 'a468f2c5-47b2-5eed-ad29-fecb8986ea6c', 'e7f30067-08f4-5e60-b7fc-e7e414c60673', 'c658f569-6721-5cc1-bc2e-13c9c8ce6880', 'e17e5232-9ecc-5926-acf2-9aa63f1b7f36', '5c130aca-9284-5e45-beb6-cf8159eb00bf', 'a420e721-78ec-5121-bf37-770bcd7bc80a', 'ca89af1f-c550-5db6-bfbf-cea35867b815', '70165399-b26e-5c48-bf50-eb044bf4b6f5', 'f1a176b2-6d1b-52c7-9692-2474c3adc5be', '5b3847c3-20e6-569b-b551-7787c91ea69e', '43b98574-821d-5687-a778-94709bb3a30d', '1453f264-dc94-55d2-9f0f-da1633668a9b', '66f66678-aa40-5715-bbec-5642b7252b0d', 'c35d1b1d-b552-5dfc-9b0c-231c1091e0d2', '6a17cbfa-3279-5b7b-946e-d582b126a2ad', 'e2fa48e6-95b1-5b5b-bd0e-8981bf8554ef', '7ebdbe30-d783-59a6-afa9-9cc93d8e08f9', 'bd59f524-2326-538f-a89f-7cbaf246c753', 'b2c7de9b-76a7-5bb6-95de-5a093d5da335', 'e0b925bb-1d4b-5c53-a9db-e3ed4881e810', 'a048d270-4714-5d90-ac88-eefc9770c604', 'bd844a1d-f44d-51ca-9380-7ebbe68bb897', '3f9665af-9708-5878-9f16-110e33c2eae0', '07240ead-8b24-5c4a-b355-13819ea6b307', 'f95d629c-3e5a-5a64-bba5-60cbd0b230f6', 'e1c5088c-93ca-5ff2-bfe1-6623ca34bd90', 'e3cfbee8-6faa-58d4-b67a-53b7d90a3229', '86054d5b-7f07-5f4a-89b2-7c4cbce8ca9c', 'd210cd4a-ef53-5397-a7e1-0b1ff33bcb6e', '976b50b0-d2af-57bb-b99c-a0316e576e9a', '0dd3bb3f-d4e6-5e3a-88b0-069c008a9329', '77ccc329-d163-5e46-91a8-d78e7b84ccb5', 'eecc9f5f-c705-599d-8b51-15a59d6ec582', '7ede8f06-9c17-5326-8706-3e885b62d185', '89d75696-3e7f-532f-a655-f40926114bc7', 'c0ddb519-87f6-50ea-87b8-510f98f6fed6', '216f2521-9cc3-5395-b0c5-03e1e9d5d93a', '15e1f1d5-bdd4-5323-98bc-187e641fbaba', '113aba68-925b-5728-9e46-a8c45bcf55e0', 'bcbdec32-5b32-558b-acfa-491034e51ff5', 'b23fd5f0-24ac-5a40-b9f7-3b1947a579de', '1a50006d-8386-5944-910c-289626e8a87d', 'd312a139-9056-5b07-a802-92ea9af8c0eb', '54cca38e-4df0-5f42-8a59-44c14fb892ee', '82d6b241-e096-5ddf-9175-b9484fc6a67c', '7ed006a3-5bda-557c-89b7-cbdea41f451a', 'a9f79b60-506b-55e1-a246-79edd7340f6e', 'b0dfe3e1-a3bd-5f18-a04e-278452361620', '7268aae7-15f7-5ec8-b24f-6267e34066a6', '9c48efa8-a4e2-5006-8af2-8caa9e2e1a2c', 'f7cd261c-59a8-5b2d-bbc4-dd390a865eed', '31f4a24f-a032-5825-9739-332a085ce95d', 'f208c1ba-3e10-5ed5-8c87-16d16bce00e8', '5b9a7e3d-a3ee-5d3e-bd54-8a61b24d224b');

commit;
