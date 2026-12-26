-- InstanTrack: group chats and reactions.
--
--   track.groups         name + owner; up to 10 people
--   track.group_members  who is in a group. You can only add your own friends, everyone can leave.
--   track.messages       stays the delivery queue: track.send_to_group writes one row per member, so
--                        fetch-and-delete works as in a chat of two. All rows share `message_id` and one
--                        photo; the last member who fetched it deletes the photo.
--   kind 'reaction'      {"target": message id, "emoji": …, "author": …} – a normal message that the app
--                        attaches to the target.
--
-- Both group tables are only reachable through the functions below (RLS on, no grants).

create table track.groups (
    id         uuid primary key,
    name       text not null check (char_length(btrim(name)) between 1 and 40),
    owner_id   uuid references auth.users (id) on delete set null,
    created_at timestamptz not null default now()
);

create index on track.groups (owner_id);

create table track.group_members (
    group_id  uuid not null references track.groups (id) on delete cascade,
    user_id   uuid not null references auth.users (id) on delete cascade,
    joined_at timestamptz not null default clock_timestamp(),
    primary key (group_id, user_id)
);

create index on track.group_members (user_id);

alter table track.groups enable row level security;
alter table track.group_members enable row level security;
grant select, insert, update, delete on track.groups, track.group_members to service_role;

-- ---------------------------------------------------------------------------
-- Messages: group rows and reactions
-- ---------------------------------------------------------------------------

alter table track.messages
    add column group_id   uuid references track.groups (id) on delete cascade,
    -- The same for every member (reactions refer to it); null in a chat of two, where `id` is enough.
    add column message_id uuid,
    add constraint messages_group_pair check ((group_id is null) = (message_id is null));

create index on track.messages (group_id) where group_id is not null;
create index on track.messages (photo_path) where photo_path is not null;
-- A retry of the same group message never arrives twice.
create unique index messages_group_once on track.messages (recipient_id, message_id) where message_id is not null;

-- Replace the two checks from migration 18 (found by content, their names were generated).
do $$
declare
    c record;
begin
    for c in
        select conname from pg_catalog.pg_constraint
        where conrelid = 'track.messages'::regclass and contype = 'c' and conname <> 'messages_group_pair'
          and (pg_catalog.pg_get_constraintdef(oid) like '%photo_path%'
               or pg_catalog.pg_get_constraintdef(oid) like '%goal_reached%')
    loop
        execute format('alter table track.messages drop constraint %I', c.conname);
    end loop;
end;
$$;

alter table track.messages
    add constraint messages_kind_known check (kind in ('text', 'check_in', 'goal_reached', 'reaction')),
    add constraint messages_photo_own check (
        photo_path is null
        or photo_path = sender_id::text || '/' || coalesce(message_id, id)::text || '.jpg');

-- Directly only to friends; group rows come from track.send_to_group.
drop policy "messages: send to friends" on track.messages;
create policy "messages: send to friends" on track.messages
    for insert to authenticated
    with check (sender_id = (select auth.uid()) and group_id is null and message_id is null
                and track.are_friends(sender_id, recipient_id));

-- A group photo stays until the last member fetched it.
create or replace function track.may_delete_photo(path text)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
    select exists (select 1 from track.messages m where m.photo_path = path and m.recipient_id = auth.uid())
       and not exists (select 1 from track.messages m
                       where m.photo_path = path and m.recipient_id <> auth.uid() and m.expires_at > now())
$$;

revoke all on function track.may_delete_photo(text) from public, anon;
grant execute on function track.may_delete_photo(text) to authenticated;

drop policy "track-chat: sender or recipient deletes" on storage.objects;
create policy "track-chat: sender or last recipient deletes" on storage.objects
    for delete to authenticated
    using (bucket_id = 'track-chat' and (
        (storage.foldername(name))[1] = (select auth.uid())::text
        or track.may_delete_photo(name)
    ));

-- ---------------------------------------------------------------------------
-- Leaving (also through account deletion)
-- ---------------------------------------------------------------------------

create or replace function track.after_member_left()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
    delete from track.messages where group_id = old.group_id and recipient_id = old.user_id;
    if not exists (select 1 from track.group_members where group_id = old.group_id) then
        delete from track.groups where id = old.group_id;
    else
        -- The longest member takes over.
        update track.groups g
        set owner_id = (select m.user_id from track.group_members m where m.group_id = g.id order by m.joined_at, m.user_id limit 1)
        where g.id = old.group_id and (g.owner_id is null or g.owner_id = old.user_id);
    end if;
    return null;
end;
$$;

revoke all on function track.after_member_left() from public, anon, authenticated;
create trigger after_member_left after delete on track.group_members
    for each row execute function track.after_member_left();

-- ---------------------------------------------------------------------------
-- RPCs
-- ---------------------------------------------------------------------------

-- Internal: adds people to a group. Only friends of the caller, at most 10 people, and nobody who has a
-- block with someone in the group (the message stays vague, a block is never revealed).
create or replace function track.join_people(gid uuid, people uuid[])
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
    me uuid := auth.uid();
    person uuid;
begin
    perform 1 from track.groups g where g.id = gid for update;
    for person in select distinct p from unnest(people) p where p is not null and p <> me loop
        continue when exists (select 1 from track.group_members m where m.group_id = gid and m.user_id = person);
        if not track.are_friends(me, person) then
            raise exception 'only friends can be added' using errcode = '42501';
        end if;
        if exists (select 1 from track.group_members m
                   join track.blocks b on (b.blocker_id = m.user_id and b.blocked_id = person)
                                       or (b.blocker_id = person and b.blocked_id = m.user_id)
                   where m.group_id = gid) then
            raise exception 'person cannot be added' using errcode = 'P0001';
        end if;
        insert into track.group_members (group_id, user_id) values (gid, person);
    end loop;
    if (select count(*) from track.group_members m where m.group_id = gid) > 10 then
        raise exception 'group is full' using errcode = 'P0001';
    end if;
end;
$$;

revoke all on function track.join_people(uuid, uuid[]) from public, anon, authenticated;

create or replace function track.is_member(gid uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
    select exists (select 1 from track.group_members m where m.group_id = gid and m.user_id = auth.uid())
$$;

revoke all on function track.is_member(uuid) from public, anon, authenticated;

-- The app chooses the id, so a retry finds the group it already created.
create or replace function track.create_group(gid uuid, group_name text, people uuid[])
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
    me uuid := auth.uid();
begin
    if me is null then
        raise exception 'not authenticated' using errcode = '42501';
    end if;
    if exists (select 1 from track.groups g where g.id = gid) then
        if exists (select 1 from track.groups g where g.id = gid and g.owner_id = me) then
            return;
        end if;
        raise exception 'group exists' using errcode = '42501';
    end if;
    if not exists (select 1 from track.profiles p where p.id = me) then
        raise exception 'create your profile first' using errcode = 'P0001';
    end if;
    if (select count(*) from track.groups g where g.owner_id = me) >= 30 then
        raise exception 'too many groups' using errcode = 'P0001';
    end if;
    insert into track.groups (id, name, owner_id) values (gid, btrim(group_name), me);
    insert into track.group_members (group_id, user_id) values (gid, me);
    perform track.join_people(gid, people);
    if (select count(*) from track.group_members m where m.group_id = gid) < 2 then
        raise exception 'a group needs people' using errcode = 'P0001';
    end if;
end;
$$;

create or replace function track.add_to_group(gid uuid, people uuid[])
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
    if not track.is_member(gid) then
        raise exception 'not a member' using errcode = '42501';
    end if;
    perform track.join_people(gid, people);
end;
$$;

create or replace function track.rename_group(gid uuid, group_name text)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
    if not track.is_member(gid) then
        raise exception 'not a member' using errcode = '42501';
    end if;
    update track.groups set name = btrim(group_name) where id = gid;
end;
$$;

-- Yourself (leave) or, as the owner, someone else.
create or replace function track.leave_group(gid uuid, person uuid default null)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
    me uuid := auth.uid();
begin
    if me is null then
        raise exception 'not authenticated' using errcode = '42501';
    end if;
    if person is not null and person <> me
       and not exists (select 1 from track.groups g where g.id = gid and g.owner_id = me) then
        raise exception 'only the owner removes people' using errcode = '42501';
    end if;
    delete from track.group_members where group_id = gid and user_id = coalesce(person, me);
end;
$$;

-- My groups with everyone's names (members see each other, also without being friends).
create or replace function track.my_groups()
returns table (id uuid, name text, owner_id uuid, created_at timestamptz, members jsonb)
language sql
stable
security definer
set search_path = ''
as $$
    select g.id, g.name, g.owner_id, g.created_at,
           (select jsonb_agg(jsonb_build_object('id', m.user_id, 'display_name', coalesce(p.display_name, 'Instan-Freund:in'))
                             order by m.joined_at, m.user_id)
            from track.group_members m left join track.profiles p on p.id = m.user_id
            where m.group_id = g.id)
    from track.groups g
    where exists (select 1 from track.group_members mine where mine.group_id = g.id and mine.user_id = auth.uid())
$$;

-- One row per other member, except where one of the two blocked the other.
create or replace function track.send_to_group(gid uuid, mid uuid, message_kind text, message_body jsonb, photo text, sent timestamptz)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
    me uuid := auth.uid();
begin
    if not track.is_member(gid) then
        raise exception 'not a member' using errcode = '42501';
    end if;
    insert into track.messages (id, sender_id, recipient_id, kind, body, photo_path, sent_at, group_id, message_id)
    select gen_random_uuid(), me, m.user_id, message_kind, message_body, photo, sent, gid, mid
    from track.group_members m
    where m.group_id = gid and m.user_id <> me
      and not exists (select 1 from track.blocks b where (b.blocker_id = me and b.blocked_id = m.user_id)
                                                      or (b.blocker_id = m.user_id and b.blocked_id = me))
    on conflict do nothing;
end;
$$;

-- As before, plus: waiting group messages of the blocked person never reach me.
create or replace function track.block_user(other uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
    me uuid := auth.uid();
begin
    if me is null then
        raise exception 'not authenticated' using errcode = '42501';
    end if;
    if other is null or other = me then
        raise exception 'invalid user' using errcode = 'P0001';
    end if;
    delete from track.friendships where user_a = least(me, other) and user_b = greatest(me, other);
    insert into track.blocks (blocker_id, blocked_id) values (me, other) on conflict do nothing;
    delete from track.messages where sender_id = other and recipient_id = me and (photo_path is null or group_id is not null);
end;
$$;

revoke all on function track.create_group(uuid, text, uuid[]) from public, anon;
revoke all on function track.add_to_group(uuid, uuid[]) from public, anon;
revoke all on function track.rename_group(uuid, text) from public, anon;
revoke all on function track.leave_group(uuid, uuid) from public, anon;
revoke all on function track.my_groups() from public, anon;
revoke all on function track.send_to_group(uuid, uuid, text, jsonb, text, timestamptz) from public, anon;
grant execute on function track.create_group(uuid, text, uuid[]) to authenticated;
grant execute on function track.add_to_group(uuid, uuid[]) to authenticated;
grant execute on function track.rename_group(uuid, text) to authenticated;
grant execute on function track.leave_group(uuid, uuid) to authenticated;
grant execute on function track.my_groups() to authenticated;
grant execute on function track.send_to_group(uuid, uuid, text, jsonb, text, timestamptz) to authenticated;
