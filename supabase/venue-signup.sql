-- Lets people create their own venue accounts.
-- Run once in the Supabase SQL editor if you ran an earlier schema.sql. New projects do not need it.

create or replace function public.register_venue(p jsonb) returns text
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

revoke execute on function public.register_venue(jsonb) from public, anon;
grant execute on function public.register_venue(jsonb) to authenticated;
