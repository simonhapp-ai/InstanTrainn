-- InstanTrain core schema.
-- Conventions:
--   * UUID primary keys generated on the client (idempotent upserts from the offline outbox).
--   * updated_at is written by the client and drives last-write-wins.
--   * synced_at is set by the server on every write and is the pull cursor.
--   * deleted_at = soft delete. Sets are never hard-deleted by the app.
--   * Every user-owned table has user_id -> auth.users ON DELETE CASCADE (account deletion).

create schema if not exists private;

-- ---------------------------------------------------------------------------
-- System data (readable by everyone, writable only by migrations)
-- ---------------------------------------------------------------------------

create table public.exercises (
    id                uuid primary key,
    name              text not null unique,
    muscle_group      text not null,
    secondary_muscles text[] not null default '{}',
    movement_pattern  text not null,
    equipment         text not null,
    load_type         text not null default 'total' check (load_type in ('total', 'per_hand', 'bodyweight', 'assistance')),
    unit_type         text not null default 'weight_reps' check (unit_type in ('weight_reps', 'bodyweight_reps', 'duration')),
    instructions      text not null default '',
    aliases           text[] not null default '{}',
    conversion_group  text,
    relative_load     numeric check (relative_load is null or relative_load > 0),
    increment_kg      numeric not null default 2.5 check (increment_kg >= 0),
    target_reps       integer not null default 10 check (target_reps > 0),
    is_compound       boolean not null default false,
    symbol            text not null default 'dumbbell.fill',
    is_system         boolean not null default true,
    created_at        timestamptz not null default now(),
    updated_at        timestamptz not null default now()
);

create table public.conversion_rules (
    id              uuid primary key,
    source_exercise uuid not null references public.exercises (id) on delete cascade,
    target_exercise uuid not null references public.exercises (id) on delete cascade,
    factor          numeric not null check (factor > 0 and factor < 10),
    confidence      numeric not null check (confidence between 0 and 1),
    description     text not null default '',
    unique (source_exercise, target_exercise),
    check (source_exercise <> target_exercise)
);

-- ---------------------------------------------------------------------------
-- User data
-- ---------------------------------------------------------------------------

create table public.profiles (
    id                    uuid primary key references auth.users (id) on delete cascade,
    email                 text,
    display_name          text check (char_length(display_name) <= 80),
    units                 text not null default 'kg' check (units in ('kg', 'lb')),
    goal_phase            text not null default 'maintenance' check (goal_phase in ('bulk', 'cut', 'maintenance')),
    goal_phase_started_at timestamptz,
    calorie_target        integer check (calorie_target between 0 and 20000),
    protein_target        integer check (protein_target between 0 and 1000),
    created_at            timestamptz not null default now(),
    updated_at            timestamptz not null default now(),
    synced_at             timestamptz not null default now()
);

create table public.custom_exercises (
    id               uuid primary key,
    user_id          uuid not null references auth.users (id) on delete cascade,
    name             text not null check (char_length(name) between 1 and 80),
    muscle_group     text not null,
    movement_pattern text not null default 'other',
    equipment        text not null,
    conversion_group text,
    created_at       timestamptz not null default now(),
    updated_at       timestamptz not null default now(),
    deleted_at       timestamptz,
    synced_at        timestamptz not null default now()
);

create table public.workout_sessions (
    id               uuid primary key,
    user_id          uuid not null references auth.users (id) on delete cascade,
    started_at       timestamptz not null,
    ended_at         timestamptz,
    duration_seconds integer check (duration_seconds >= 0),
    paused_at        timestamptz,
    paused_seconds   integer not null default 0 check (paused_seconds >= 0),
    focus            text not null,
    notes            text check (char_length(notes) <= 2000),
    created_at       timestamptz not null default now(),
    updated_at       timestamptz not null default now(),
    deleted_at       timestamptz,
    synced_at        timestamptz not null default now(),
    check (ended_at is null or ended_at >= started_at)
);

create table public.workout_exercises (
    id                 uuid primary key,
    user_id            uuid not null references auth.users (id) on delete cascade,
    workout_id         uuid not null references public.workout_sessions (id) on delete cascade,
    exercise_id        uuid references public.exercises (id),
    custom_exercise_id uuid references public.custom_exercises (id) on delete cascade,
    position           integer not null default 0,
    source_exercise_id uuid,
    conversion_used    boolean not null default false,
    conversion_factor  numeric check (conversion_factor is null or conversion_factor > 0),
    planned_sets       integer not null default 3 check (planned_sets between 1 and 50),
    created_at         timestamptz not null default now(),
    updated_at         timestamptz not null default now(),
    deleted_at         timestamptz,
    synced_at          timestamptz not null default now(),
    check (num_nonnulls(exercise_id, custom_exercise_id) = 1)
);

create table public.set_logs (
    id                  uuid primary key,
    user_id             uuid not null references auth.users (id) on delete cascade,
    workout_exercise_id uuid not null references public.workout_exercises (id) on delete cascade,
    set_number          integer not null check (set_number between 1 and 100),
    weight              numeric not null default 0 check (weight >= 0 and weight < 2000),
    reps                integer not null check (reps between 0 and 10000),
    rir                 smallint check (rir between 0 and 10),
    completed           boolean not null default true,
    performed_at        timestamptz not null,
    created_at          timestamptz not null default now(),
    updated_at          timestamptz not null default now(),
    deleted_at          timestamptz,
    synced_at           timestamptz not null default now()
);

create table public.food_products (
    id                uuid primary key,
    -- NULL = shared product (reserved for future curated data; clients cannot create these).
    user_id           uuid references auth.users (id) on delete cascade,
    barcode           text check (barcode ~ '^[0-9]{8,14}$'),
    name              text not null check (char_length(name) between 1 and 200),
    brand             text,
    calories_per_100g numeric check (calories_per_100g >= 0),
    protein_per_100g  numeric check (protein_per_100g >= 0),
    carbs_per_100g    numeric check (carbs_per_100g >= 0),
    fat_per_100g      numeric check (fat_per_100g >= 0),
    serving_size      text,
    serving_grams     numeric check (serving_grams > 0),
    source            text not null default 'manual' check (source in ('open_food_facts', 'manual', 'quick_add')),
    image_url         text,
    created_at        timestamptz not null default now(),
    updated_at        timestamptz not null default now(),
    deleted_at        timestamptz,
    synced_at         timestamptz not null default now()
);

create table public.food_entries (
    id              uuid primary key,
    user_id         uuid not null references auth.users (id) on delete cascade,
    food_product_id uuid references public.food_products (id) on delete set null,
    name            text not null check (char_length(name) between 1 and 200),
    amount          numeric not null check (amount > 0),
    unit            text not null default 'g',
    -- NULL means "unknown" – values are never invented.
    calories        numeric check (calories >= 0),
    protein         numeric check (protein >= 0),
    carbs           numeric check (carbs >= 0),
    fat             numeric check (fat >= 0),
    consumed_at     timestamptz not null,
    created_at      timestamptz not null default now(),
    updated_at      timestamptz not null default now(),
    deleted_at      timestamptz,
    synced_at       timestamptz not null default now()
);

-- Manually logged body weight only. Apple Health data is never uploaded.
create table public.body_weight_entries (
    id          uuid primary key,
    user_id     uuid not null references auth.users (id) on delete cascade,
    weight_kg   numeric not null check (weight_kg between 20 and 400),
    measured_at timestamptz not null,
    created_at  timestamptz not null default now(),
    updated_at  timestamptz not null default now(),
    deleted_at  timestamptz,
    synced_at   timestamptz not null default now()
);

create table public.user_conversion_preferences (
    id              uuid primary key,
    user_id         uuid not null references auth.users (id) on delete cascade,
    source_exercise uuid not null,
    target_exercise uuid not null,
    personal_factor numeric not null check (personal_factor > 0 and personal_factor < 10),
    sample_count    integer not null default 1 check (sample_count >= 1),
    created_at      timestamptz not null default now(),
    updated_at      timestamptz not null default now(),
    deleted_at      timestamptz,
    synced_at       timestamptz not null default now(),
    unique (user_id, source_exercise, target_exercise)
);

-- One row per device: when it last synced and how much was still pending.
create table public.sync_metadata (
    id            uuid primary key,
    user_id       uuid not null references auth.users (id) on delete cascade,
    device_id     text not null,
    last_push_at  timestamptz,
    last_pull_at  timestamptz,
    app_version   text,
    pending_count integer not null default 0,
    updated_at    timestamptz not null default now(),
    unique (user_id, device_id)
);

-- Rejected stale writes (last-write-wins). Written by a trigger only.
create table public.sync_conflicts (
    id                  bigint generated always as identity primary key,
    user_id             uuid not null references auth.users (id) on delete cascade,
    table_name          text not null,
    row_id              uuid not null,
    rejected_updated_at timestamptz not null,
    kept_updated_at     timestamptz not null,
    detected_at         timestamptz not null default now()
);

-- ---------------------------------------------------------------------------
-- Indexes for pulls (synced_at cursor) and history queries
-- ---------------------------------------------------------------------------

create index on public.profiles (synced_at);
create index on public.custom_exercises (user_id, synced_at);
create index on public.workout_sessions (user_id, synced_at);
create index on public.workout_sessions (user_id, started_at desc);
create index on public.workout_exercises (user_id, synced_at);
create index on public.workout_exercises (workout_id);
create index on public.workout_exercises (user_id, exercise_id);
create index on public.set_logs (user_id, synced_at);
create index on public.set_logs (workout_exercise_id);
create index on public.food_products (user_id, synced_at);
create index on public.food_products (barcode);
create index on public.food_entries (user_id, synced_at);
create index on public.food_entries (user_id, consumed_at desc);
create index on public.body_weight_entries (user_id, synced_at);
create index on public.user_conversion_preferences (user_id, synced_at);
create index on public.sync_conflicts (user_id, detected_at desc);

-- ---------------------------------------------------------------------------
-- Sync triggers
-- ---------------------------------------------------------------------------

-- Sets the server-side pull cursor and enforces last-write-wins on updated_at.
-- A stale update (older updated_at than the stored row) is skipped and logged;
-- the newer server row then reaches the client on its next pull.
create or replace function private.sync_write_guard()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
    owner uuid;
begin
    if tg_op = 'UPDATE' and new.updated_at < old.updated_at then
        owner := coalesce((to_jsonb(old) ->> 'user_id')::uuid, (to_jsonb(old) ->> 'id')::uuid);
        insert into public.sync_conflicts (user_id, table_name, row_id, rejected_updated_at, kept_updated_at)
        values (owner, tg_table_name, old.id, new.updated_at, old.updated_at);
        return null;
    end if;
    new.synced_at := clock_timestamp();
    return new;
end;
$$;

revoke all on function private.sync_write_guard() from public;

do $$
declare
    t text;
begin
    foreach t in array array[
        'profiles', 'custom_exercises', 'workout_sessions', 'workout_exercises', 'set_logs',
        'food_products', 'food_entries', 'body_weight_entries', 'user_conversion_preferences'
    ]
    loop
        execute format(
            'create trigger sync_write_guard before insert or update on public.%I
             for each row execute function private.sync_write_guard()', t);
    end loop;
end;
$$;
