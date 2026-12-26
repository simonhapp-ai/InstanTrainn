-- InstanTrack: food photos are recognised by Gemma 4 on Cloudflare Workers AI (edge function `food-photo`).
-- The free allocation is shared by everyone, so each account gets a daily share. Only a counter is stored –
-- never the photo or what was on it.

create table track.photo_scans (
    user_id uuid not null references auth.users (id) on delete cascade,
    -- UTC, like Cloudflare's daily reset.
    day     date not null,
    count   int  not null default 0 check (count >= 0),
    primary key (user_id, day)
);

create index on track.photo_scans (day);

alter table track.photo_scans enable row level security;

-- People may see their own counter; only the edge function (service role) changes it.
grant select on track.photo_scans to authenticated;
grant select, insert, update, delete on track.photo_scans to service_role;

create policy "photo_scans: own" on track.photo_scans
    for select to authenticated using (user_id = (select auth.uid()));

-- Books one scan. 'ok', 'user_limit' (this account is done for today) or 'total_limit' (everyone is).
-- The conditional upsert is atomic: parallel requests can never exceed the user's share.
create or replace function track.claim_photo_scan(uid uuid, user_limit int, total_limit int)
returns text
language plpgsql
set search_path = ''
as $$
declare
    today date := (now() at time zone 'utc')::date;
    booked int;
begin
    if user_limit < 1 then
        return 'user_limit';
    end if;
    if (select coalesce(sum(s.count), 0) from track.photo_scans s where s.day = today) >= total_limit then
        return 'total_limit';
    end if;
    delete from track.photo_scans s where s.user_id = uid and s.day < today - 7;
    insert into track.photo_scans as s (user_id, day, count) values (uid, today, 1)
    on conflict (user_id, day) do update set count = s.count + 1 where s.count < user_limit
    returning s.count into booked;
    return case when booked is null then 'user_limit' else 'ok' end;
end;
$$;

revoke all on function track.claim_photo_scan(uuid, int, int) from public, anon, authenticated;
grant execute on function track.claim_photo_scan(uuid, int, int) to service_role;
