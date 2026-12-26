-- InstanTrack (sibling app, calorie tracker) shares this project: one Instan account for both apps.
-- Its tables live in their own schema `track`, so InstanTrain's `public` stays untouched.
-- Only the social part goes to the server: the food diary stays on the phone.
--
--   track.profiles     name + friend code (visible to friends only)
--   track.friendships  one row per pair (user_a < user_b), created through a friend code
--   track.blocks       who blocked whom: ends the friendship, a code no longer works in either direction
--   track.messages     a delivery queue, not a chat history: the recipient's app fetches a message,
--                      stores it on the phone and deletes it here (photo included). Unfetched
--                      messages expire after 7 days and are cleaned up by the sender's app.
--   storage track-chat chat photos at <sender id>/<message id>.jpg, readable by sender + recipient.
--
-- The schema must be listed under Data API → Exposed schemas in the dashboard (config.toml locally).

create schema track;

revoke all on schema track from public, anon;
grant usage on schema track to authenticated, service_role;

-- ---------------------------------------------------------------------------
-- Profiles
-- ---------------------------------------------------------------------------

-- 8 characters without look-alikes (no 0/O, 1/I/L), unique. Security definer: it must see every code.
create or replace function track.new_friend_code()
returns text
language plpgsql
volatile
security definer
set search_path = ''
as $$
declare
    alphabet constant text := 'ABCDEFGHJKMNPQRSTUVWXYZ23456789';
    code text;
begin
    loop
        code := '';
        for i in 1..8 loop
            code := code || substr(alphabet, 1 + floor(random() * length(alphabet))::int, 1);
        end loop;
        exit when not exists (select 1 from track.profiles where friend_code = code);
    end loop;
    return code;
end;
$$;

create table track.profiles (
    id           uuid primary key references auth.users (id) on delete cascade,
    display_name text not null check (char_length(display_name) between 1 and 40),
    friend_code  text not null unique check (friend_code ~ '^[A-Z2-9]{8}$'),
    created_at   timestamptz not null default now(),
    updated_at   timestamptz not null default now()
);

alter table track.profiles alter column friend_code set default track.new_friend_code();

-- ---------------------------------------------------------------------------
-- Friendships
-- ---------------------------------------------------------------------------

create table track.friendships (
    user_a     uuid not null references auth.users (id) on delete cascade,
    user_b     uuid not null references auth.users (id) on delete cascade,
    created_at timestamptz not null default now(),
    primary key (user_a, user_b),
    check (user_a < user_b)
);

create index on track.friendships (user_b);

create or replace function track.are_friends(a uuid, b uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
    select exists (
        select 1 from track.friendships
        where user_a = least(a, b) and user_b = greatest(a, b)
    )
$$;

-- Blocking (App Store guideline 1.2: users can block abusive users). Only through track.block_user.
create table track.blocks (
    blocker_id uuid not null references auth.users (id) on delete cascade,
    blocked_id uuid not null references auth.users (id) on delete cascade,
    created_at timestamptz not null default now(),
    primary key (blocker_id, blocked_id),
    check (blocker_id <> blocked_id)
);

create index on track.blocks (blocked_id);

-- ---------------------------------------------------------------------------
-- Messages (delivery queue)
-- ---------------------------------------------------------------------------

create table track.messages (
    id           uuid primary key,
    sender_id    uuid not null references auth.users (id) on delete cascade,
    recipient_id uuid not null references auth.users (id) on delete cascade,
    kind         text not null check (kind in ('text', 'check_in', 'goal_reached')),
    -- text: {"text": …}; check_in: the snapshot (slot, title, emojis, kcal, protein, carbs, fat, day_progress)
    body         jsonb not null default '{}'::jsonb check (jsonb_typeof(body) = 'object' and pg_column_size(body) <= 4096),
    photo_path   text,
    sent_at      timestamptz not null,
    created_at   timestamptz not null default now(),
    expires_at   timestamptz not null default now() + interval '7 days',
    check (sender_id <> recipient_id),
    check (photo_path is null or photo_path = sender_id::text || '/' || id::text || '.jpg')
);

create index on track.messages (recipient_id, created_at);
create index on track.messages (sender_id, expires_at);

-- ---------------------------------------------------------------------------
-- Grants + RLS
-- ---------------------------------------------------------------------------

alter table track.profiles enable row level security;
alter table track.friendships enable row level security;
alter table track.messages enable row level security;
alter table track.blocks enable row level security;

grant select on track.profiles to authenticated;
grant insert (id, display_name) on track.profiles to authenticated;
grant update (display_name, updated_at) on track.profiles to authenticated;
grant select, delete on track.friendships to authenticated;
grant select, insert, delete on track.messages to authenticated;
grant select, delete on track.blocks to authenticated;

grant select, insert, update, delete on all tables in schema track to service_role;
grant execute on function track.are_friends(uuid, uuid) to authenticated, service_role;
revoke all on function track.new_friend_code() from public;
grant execute on function track.new_friend_code() to authenticated, service_role;

create policy "profiles: own or friends" on track.profiles
    for select to authenticated
    using (id = (select auth.uid()) or track.are_friends((select auth.uid()), id));
create policy "profiles: insert own" on track.profiles
    for insert to authenticated with check (id = (select auth.uid()));
create policy "profiles: update own" on track.profiles
    for update to authenticated using (id = (select auth.uid())) with check (id = (select auth.uid()));

-- Friendships are created only through track.add_friend (a friend code), never inserted directly.
create policy "friendships: members read" on track.friendships
    for select to authenticated using ((select auth.uid()) in (user_a, user_b));
create policy "friendships: members end" on track.friendships
    for delete to authenticated using ((select auth.uid()) in (user_a, user_b));

-- The blocker sees and lifts their own blocks; the blocked person never learns about it.
create policy "blocks: own" on track.blocks
    for select to authenticated using (blocker_id = (select auth.uid()));
create policy "blocks: lift own" on track.blocks
    for delete to authenticated using (blocker_id = (select auth.uid()));

create policy "messages: send to friends" on track.messages
    for insert to authenticated
    with check (sender_id = (select auth.uid()) and track.are_friends(sender_id, recipient_id));
create policy "messages: sender or recipient reads" on track.messages
    for select to authenticated
    using (sender_id = (select auth.uid()) or (recipient_id = (select auth.uid()) and expires_at > now()));
create policy "messages: sender or recipient deletes" on track.messages
    for delete to authenticated
    using ((select auth.uid()) in (sender_id, recipient_id));

-- ---------------------------------------------------------------------------
-- RPCs
-- ---------------------------------------------------------------------------

-- Adds the owner of a friend code as a friend (both directions at once – the code was shared on purpose).
create or replace function track.add_friend(code text)
returns table (id uuid, display_name text, since timestamptz)
language plpgsql
security definer
set search_path = ''
as $$
declare
    me uuid := auth.uid();
    other uuid;
begin
    if me is null then
        raise exception 'not authenticated' using errcode = '42501';
    end if;
    if not exists (select 1 from track.profiles p where p.id = me) then
        raise exception 'create your profile first' using errcode = 'P0001';
    end if;
    select p.id into other from track.profiles p where p.friend_code = upper(btrim(code));
    if other is null then
        raise exception 'friend code not found' using errcode = 'P0002';
    end if;
    if other = me then
        raise exception 'that is your own code' using errcode = 'P0001';
    end if;
    -- A block in either direction looks like an unknown code (the blocked person learns nothing).
    if exists (select 1 from track.blocks b where (b.blocker_id = me and b.blocked_id = other)
                                            or (b.blocker_id = other and b.blocked_id = me)) then
        raise exception 'friend code not found' using errcode = 'P0002';
    end if;
    insert into track.friendships (user_a, user_b) values (least(me, other), greatest(me, other))
    on conflict do nothing;
    return query
        select p.id, p.display_name, f.created_at
        from track.profiles p
        join track.friendships f on f.user_a = least(me, other) and f.user_b = greatest(me, other)
        where p.id = other;
end;
$$;

-- My friends with their names and since when.
create or replace function track.my_friends()
returns table (id uuid, display_name text, since timestamptz)
language sql
stable
security definer
set search_path = ''
as $$
    select p.id, p.display_name, f.created_at
    from track.friendships f
    join track.profiles p on p.id = case when f.user_a = auth.uid() then f.user_b else f.user_a end
    where auth.uid() in (f.user_a, f.user_b)
$$;

-- Ends the friendship, blocks future friend requests both ways and drops their waiting messages to me.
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
    delete from track.messages where sender_id = other and recipient_id = me and photo_path is null;
end;
$$;

revoke all on function track.block_user(uuid) from public, anon;
grant execute on function track.block_user(uuid) to authenticated;
revoke all on function track.add_friend(text) from public, anon;
revoke all on function track.my_friends() from public, anon;
grant execute on function track.add_friend(text) to authenticated;
grant execute on function track.my_friends() to authenticated;

-- ---------------------------------------------------------------------------
-- Storage: chat photos (private bucket, JPEG ≤ 512 KB)
-- ---------------------------------------------------------------------------

insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('track-chat', 'track-chat', false, 524288, array['image/jpeg'])
on conflict (id) do nothing;

-- Upload only into your own folder.
create policy "track-chat: upload own" on storage.objects
    for insert to authenticated
    with check (bucket_id = 'track-chat' and (storage.foldername(name))[1] = (select auth.uid())::text);
create policy "track-chat: replace own" on storage.objects
    for update to authenticated
    using (bucket_id = 'track-chat' and (storage.foldername(name))[1] = (select auth.uid())::text)
    with check (bucket_id = 'track-chat' and (storage.foldername(name))[1] = (select auth.uid())::text);
-- The sender and the recipient of a pending message may read and delete its photo.
create policy "track-chat: sender or recipient reads" on storage.objects
    for select to authenticated
    using (bucket_id = 'track-chat' and (
        (storage.foldername(name))[1] = (select auth.uid())::text
        or exists (select 1 from track.messages m where m.photo_path = objects.name and m.recipient_id = (select auth.uid()))
    ));
create policy "track-chat: sender or recipient deletes" on storage.objects
    for delete to authenticated
    using (bucket_id = 'track-chat' and (
        (storage.foldername(name))[1] = (select auth.uid())::text
        or exists (select 1 from track.messages m where m.photo_path = objects.name and m.recipient_id = (select auth.uid()))
    ));
