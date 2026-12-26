-- InstanTrack: friend profiles – Track Score and profile pictures.
--
--   track.profiles.score  one point per photo and person it was sent to (a photo to 5 friends = 5). Counted here when
--                         the message arrives, because messages are deleted after delivery. Nobody can set it.
--   track.avatars         one small JPEG per person (base64, ≤ 60 KB). In the database instead of the storage, so it
--                         vanishes with the account and is readable for friends and shared groups only.
--   my_friends/my_groups  also return score and `avatar_at` (version of the picture; the app loads it only when new).

-- ---------------------------------------------------------------------------
-- Track Score
-- ---------------------------------------------------------------------------

alter table track.profiles add column score int not null default 0 check (score >= 0);

create or replace function track.count_photos()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
    update track.profiles p
    set score = p.score + n.photos
    from (select sender_id, count(*)::int as photos from new_messages where photo_path is not null group by sender_id) n
    where p.id = n.sender_id;
    return null;
end;
$$;

revoke all on function track.count_photos() from public, anon, authenticated;
-- Ignored duplicates (a retry of the app) are not in `new_messages`, so nothing counts twice.
create trigger count_photos after insert on track.messages
    referencing new table as new_messages
    for each statement execute function track.count_photos();

-- ---------------------------------------------------------------------------
-- Profile pictures
-- ---------------------------------------------------------------------------

create table track.avatars (
    user_id    uuid primary key references auth.users (id) on delete cascade,
    -- A JPEG starts with FF D8 FF = "/9j/".
    image      text not null check (char_length(image) between 100 and 80000 and image ~ '^/9j/[A-Za-z0-9+/]+={0,2}$'),
    updated_at timestamptz not null default clock_timestamp()
);

create or replace function track.stamp_avatar()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
    new.updated_at := clock_timestamp();
    return new;
end;
$$;

revoke all on function track.stamp_avatar() from public, anon, authenticated;
create trigger stamp_avatar before insert or update on track.avatars
    for each row execute function track.stamp_avatar();

-- Me, my friends and people in a shared group – never across a block.
create or replace function track.may_see(person uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
    select person = auth.uid()
        or ((track.are_friends(auth.uid(), person)
             or exists (select 1 from track.group_members mine
                        join track.group_members theirs on theirs.group_id = mine.group_id
                        where mine.user_id = auth.uid() and theirs.user_id = person))
            and not exists (select 1 from track.blocks b where (b.blocker_id = auth.uid() and b.blocked_id = person)
                                                            or (b.blocker_id = person and b.blocked_id = auth.uid())))
$$;

revoke all on function track.may_see(uuid) from public, anon;
grant execute on function track.may_see(uuid) to authenticated;

alter table track.avatars enable row level security;
grant select, delete on track.avatars to authenticated;
-- An upsert names both columns; the policies keep it to your own row.
grant insert (user_id, image), update (user_id, image) on track.avatars to authenticated;
grant select, insert, update, delete on track.avatars to service_role;

create policy "avatars: own, friends and groups" on track.avatars
    for select to authenticated using (track.may_see(user_id));
create policy "avatars: insert own" on track.avatars
    for insert to authenticated with check (user_id = (select auth.uid()));
create policy "avatars: update own" on track.avatars
    for update to authenticated using (user_id = (select auth.uid())) with check (user_id = (select auth.uid()));
create policy "avatars: delete own" on track.avatars
    for delete to authenticated using (user_id = (select auth.uid()));

-- ---------------------------------------------------------------------------
-- RPCs
-- ---------------------------------------------------------------------------

create or replace function track.my_profile()
returns table (id uuid, display_name text, friend_code text, score int, avatar_at timestamptz)
language sql
stable
security definer
set search_path = ''
as $$
    select p.id, p.display_name, p.friend_code, p.score, a.updated_at
    from track.profiles p left join track.avatars a on a.user_id = p.id
    where p.id = auth.uid()
$$;

-- New columns need a new function; older app versions ignore them.
drop function track.my_friends();
create function track.my_friends()
returns table (id uuid, display_name text, since timestamptz, score int, avatar_at timestamptz)
language sql
stable
security definer
set search_path = ''
as $$
    select p.id, p.display_name, f.created_at, p.score, a.updated_at
    from track.friendships f
    join track.profiles p on p.id = case when f.user_a = auth.uid() then f.user_b else f.user_a end
    left join track.avatars a on a.user_id = p.id
    where auth.uid() in (f.user_a, f.user_b)
$$;

create or replace function track.my_groups()
returns table (id uuid, name text, owner_id uuid, created_at timestamptz, members jsonb)
language sql
stable
security definer
set search_path = ''
as $$
    select g.id, g.name, g.owner_id, g.created_at,
           (select jsonb_agg(jsonb_build_object('id', m.user_id, 'display_name', coalesce(p.display_name, 'Instan-Freund:in'),
                                                'avatar_at', case when track.may_see(m.user_id) then a.updated_at end)
                             order by m.joined_at, m.user_id)
            from track.group_members m
            left join track.profiles p on p.id = m.user_id
            left join track.avatars a on a.user_id = m.user_id
            where m.group_id = g.id)
    from track.groups g
    where exists (select 1 from track.group_members mine where mine.group_id = g.id and mine.user_id = auth.uid())
$$;

revoke all on function track.my_profile() from public, anon;
revoke all on function track.my_friends() from public, anon;
revoke all on function track.my_groups() from public, anon;
grant execute on function track.my_profile() to authenticated;
grant execute on function track.my_friends() to authenticated;
grant execute on function track.my_groups() to authenticated;
