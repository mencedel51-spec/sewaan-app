-- ============================================================================
-- SEWAAN — Test harness lokal (PostgreSQL 16, BUKAN Supabase Cloud).
-- Stub skema `auth` dan `storage` yang di Supabase sudah tersedia.
-- File ini HANYA untuk pengujian lokal — JANGAN jadikan migrasi.
-- Jalankan: psql -v ON_ERROR_STOP=1 -f supabase/tests/setup_stubs.sql
-- ============================================================================

-- Peran Supabase (di Supabase sudah ada; di PG lokal harus dibuat).
do $$
begin
  if not exists (select 1 from pg_roles where rolname = 'anon') then
    create role anon nologin;
  end if;
  if not exists (select 1 from pg_roles where rolname = 'authenticated') then
    create role authenticated nologin;
  end if;
  if not exists (select 1 from pg_roles where rolname = 'service_role') then
    create role service_role nologin;
  end if;
end $$;

-- Skema auth (stub): tabel users + fungsi uid() yang membaca GUC sesi
-- 'sewaan.test_uid' (diatur per skenario uji).
create schema if not exists auth;
create table if not exists auth.users (
  id uuid primary key,
  email text,
  created_at timestamptz not null default now()
);
create or replace function auth.uid() returns uuid
  language sql stable as $$
    select nullif(current_setting('sewaan.test_uid', true), '')::uuid;
  $$;

-- Skema storage (stub): buckets + objects minimal.
create schema if not exists storage;
create table if not exists storage.buckets (
  id text primary key,
  name text not null,
  public boolean not null default false,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create table if not exists storage.objects (
  id uuid primary key default gen_random_uuid(),
  bucket_id text references storage.buckets(id),
  name text not null,
  owner uuid,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  last_accessed_at timestamptz not null default now(),
  metadata jsonb
);
