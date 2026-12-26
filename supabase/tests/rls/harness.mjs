// Shared PGlite harness for the RLS tests: an embedded Postgres with the parts of Supabase the
// migrations rely on (roles, auth.users, auth.uid() from the JWT claims, a minimal storage schema).
import assert from 'node:assert/strict'
import { readdirSync, readFileSync } from 'node:fs'
import { join, dirname } from 'node:path'
import { fileURLToPath } from 'node:url'
import { PGlite } from '@electric-sql/pglite'

const migrationsDir = join(dirname(fileURLToPath(import.meta.url)), '../../migrations')

const bootstrap = `
  create role anon nologin;
  create role authenticated nologin;
  create role service_role nologin bypassrls;
  create schema auth;
  create table auth.users (
    id uuid primary key,
    email text,
    raw_user_meta_data jsonb default '{}'::jsonb
  );
  create function auth.uid() returns uuid language sql stable as $$
    select nullif(current_setting('request.jwt.claims', true)::jsonb ->> 'sub', '')::uuid
  $$;
  grant usage on schema auth to anon, authenticated;
  grant execute on function auth.uid() to anon, authenticated;

  -- Storage as Supabase ships it (only what the policies use).
  create schema storage;
  create table storage.buckets (
    id text primary key, name text not null, public boolean default false,
    file_size_limit bigint, allowed_mime_types text[]
  );
  create table storage.objects (
    id uuid primary key default gen_random_uuid(),
    bucket_id text references storage.buckets (id),
    name text not null,
    owner_id text default (auth.uid())::text,
    created_at timestamptz default now(),
    updated_at timestamptz default now(),
    unique (bucket_id, name)
  );
  create function storage.foldername(name text) returns text[] language sql immutable as $$
    select (string_to_array(name, '/'))[1:array_length(string_to_array(name, '/'), 1) - 1]
  $$;
  alter table storage.objects enable row level security;
  grant usage on schema storage to anon, authenticated, service_role;
  grant select, insert, update, delete on storage.objects to authenticated, service_role;
  grant select on storage.buckets to authenticated, service_role;
  grant execute on function storage.foldername(text) to authenticated, service_role;
`

/** A fresh database with every migration applied. */
export async function createDb() {
  const db = new PGlite()
  await db.exec(bootstrap)
  for (const file of readdirSync(migrationsDir).filter((f) => f.endsWith('.sql')).sort()) {
    await db.exec(readFileSync(join(migrationsDir, file), 'utf8'))
  }
  return db
}

/** Runs statements as a signed-in user (or anon when uid is null, 'service' for the secret key) inside a transaction. */
export async function as(db, uid, sql, params = []) {
  return db.transaction(async (tx) => {
    await tx.query(`set local role ${uid === 'service' ? 'service_role' : uid ? 'authenticated' : 'anon'}`)
    await tx.query(`select set_config('request.jwt.claims', $1, true)`, [
      JSON.stringify(uid ? { sub: uid, role: 'authenticated' } : { role: 'anon' }),
    ])
    return tx.query(sql, params)
  })
}

export async function rejects(promise, pattern) {
  await assert.rejects(promise, (error) => pattern.test(String(error.message)), `expected error matching ${pattern}`)
}
