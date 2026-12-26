-- InstanTrack: messages nobody fetched are deleted after 7 days by the server itself (before, the sender's app did
-- it the next time it was opened). Two hourly jobs:
--   :00  track.clean_up_messages()    rows – a little early, so 7 days is really the maximum
--   :10  edge function track-cleanup  photos no waiting message needs any more. Files can only be deleted through
--        the storage API, so the job calls the function with a token that only the vault knows (created here at
--        random, nobody has to handle it).

create or replace function track.clean_up_messages()
returns int
language plpgsql
security definer
set search_path = ''
as $$
declare
    removed int;
begin
    delete from track.messages where expires_at < now() + interval '2 hours';
    get diagnostics removed = row_count;
    return removed;
end;
$$;

-- Photos without a message. Fresh ones are left alone: the app uploads the photo first, then sends the message.
create or replace function track.orphaned_photos(max_count int)
returns setof text
language sql
stable
security definer
set search_path = ''
as $$
    select o.name
    from storage.objects o
    where o.bucket_id = 'track-chat'
      and coalesce(o.updated_at, o.created_at) < now() - interval '1 hour'
      and not exists (select 1 from track.messages m where m.photo_path = o.name)
    order by o.created_at
    limit least(greatest(max_count, 0), 1000)
$$;

create or replace function track.check_cleanup_token(token text)
returns boolean
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
    return token is not null and exists (
        select 1 from vault.decrypted_secrets s where s.name = 'track_cleanup_token' and s.decrypted_secret = token);
end;
$$;

revoke all on function track.clean_up_messages() from public, anon, authenticated;
revoke all on function track.orphaned_photos(int) from public, anon, authenticated;
revoke all on function track.check_cleanup_token(text) from public, anon, authenticated;
grant execute on function track.clean_up_messages() to service_role;
grant execute on function track.orphaned_photos(int) to service_role;
grant execute on function track.check_cleanup_token(text) to service_role;

-- The jobs need Supabase's extensions; the embedded database of the RLS tests has none of them.
do $$
begin
    if (select count(*) from pg_catalog.pg_available_extensions where name in ('pg_cron', 'pg_net', 'supabase_vault')) < 3 then
        raise notice 'pg_cron, pg_net or vault missing: clean-up jobs not scheduled';
        return;
    end if;
    create extension if not exists pg_cron;
    create extension if not exists pg_net;
    create extension if not exists supabase_vault;

    if not exists (select 1 from vault.secrets where name = 'track_cleanup_token') then
        perform vault.create_secret(
            replace(gen_random_uuid()::text || gen_random_uuid()::text, '-', ''),
            'track_cleanup_token', 'pg_cron -> edge function track-cleanup');
    end if;

    perform cron.schedule('track-clean-up-messages', '0 * * * *', 'select track.clean_up_messages()');
    perform cron.schedule('track-clean-up-photos', '10 * * * *', $job$
        select net.http_post(
            url := 'https://kyckcyfekujozyerofrd.supabase.co/functions/v1/track-cleanup',
            headers := jsonb_build_object('Content-Type', 'application/json', 'x-cleanup-token',
                (select decrypted_secret from vault.decrypted_secrets where name = 'track_cleanup_token')),
            body := '{}'::jsonb,
            timeout_milliseconds := 30000)
    $job$);
end;
$$;
