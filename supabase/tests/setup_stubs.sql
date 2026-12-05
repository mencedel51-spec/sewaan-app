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
-- Di Supabase, service_role memiliki BYPASSRLS (melewati RLS, TETAPI
-- trigger tetap fire). Tanpa ini, simulasi service_role lokal tidak
-- setara dengan Cloud (UPDATE service role akan tertahan RLS).
alter role service_role with bypassrls;
-- CATATAN: grant tabel/sequence untuk service_role TIDAK bisa di sini
-- (tabel public belum ada saat stub dijalankan) — diberikan di
-- run_local_tests.sh setelah migrasi (langkah 3b). Di Supabase,
-- service_role sudah punya hak penuh atas tabel public sejak awal.
-- (P3e — 5 Des 2026) service_role LOKAL vs CLOUD — JANGAN samakan:
--   * Lokal (stub ini): service_role adalah role biasa yang DIBUAT di
--     sini + diberi BYPASSRLS manual. Hak baca/tulisnya HANYA dari GRANT
--     eksplisit langkah 3b run_local_tests.sh (kini: tabel dasar saja —
--     view TIDAK ikut, agar GRANT view dari 0008 benar-benar diuji).
--   * Cloud (Supabase): service_role adalah role bawaan platform dengan
--     BYPASSRLS + hak bawaan atas objek skema public (termasuk view).
--   * Akibatnya: lolos lokal TIDAK membuktikan hak Cloud, dan — yang
--     lebih penting — GAGAL lokal (mis. F-VIEW-SVC) TIDAK membuktikan
--     gagal Cloud; ia membuktikan 0008 tidak memberi GRANT itu sendiri.
--     GRANT eksplisit di 0008 tetap diperlukan agar perilaku tidak
--     bergantung pada hak bawaan platform yang bisa berubah.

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
  -- owner_id (teks) adalah kolom pemilik saat ini di Supabase Storage;
  -- kolom owner (uuid) dianggap deprecated (PLAN v2 K1). Stub diperluas
  -- agar guard D3 (owner_id = auth.uid()::text) dapat diuji lokal.
  -- (I, P2 — 5 Des 2026) R-1 = UNVERIFIED: stub ini MENGISI KEDUA kolom
  -- (owner DAN owner_id) di setiap insert uji — itu TIDAK membuktikan
  -- perilaku Storage API nyata. Dari kode/dokumentasi saja TIDAK BISA
  -- dibuktikan kolom mana yang terisi pada upload di proyek Cloud
  -- sewaan-dev. Pembuktian HANYA dari upload nyata di Cloud + periksa
  -- storage.objects — gerbang S-D3-cloud tetap tercantum sebagai
  -- prasyarat deployment (lihat akhir 0008). JANGAN jadikan hasil uji
  -- lokal atas stub ini sebagai bukti perilaku Cloud.
  owner_id text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  last_accessed_at timestamptz not null default now(),
  metadata jsonb
);
-- Bila stub dijalankan di atas DB yang sudah punya tabel lama (tanpa
-- owner_id), tambahkan kolomnya.
alter table storage.objects add column if not exists owner_id text;

-- RLS AKTIF di storage.objects (di Supabase sudah aktif; stub harus
-- menyalakannya agar policy 0004/0006/0008 benar-benar diuji lokal —
-- tanpa ini policy storage tidak berlaku dan S-D3-storage tak bermakna).
alter table storage.objects enable row level security;
-- Hak tabel storage untuk peran API (di Supabase sudah ada).
grant select, insert, update, delete on storage.objects to anon, authenticated, service_role;
grant select on storage.buckets to anon, authenticated, service_role;
-- storage.foldername(name) — helper Supabase Storage (mengembalikan
-- segmen path sebagai text[]). TERKONFIRMASI dari sumber Supabase,
-- BELUM DIVERIFIKASI pada proyek ini (R-2); stub ini meniru perilakunya
-- (string_to_array) agar guard D3 dapat diuji lokal. Guard memakai
-- foldername() hanya bila to_regproc('storage.foldername(text)') ada,
-- cadangan split_part.
create or replace function storage.foldername(text) returns text[]
  language sql immutable as $$ select string_to_array($1, '/'); $$;

-- Hak skema untuk peran API (di Supabase sudah ada). Tanpa USAGE,
-- SET SESSION AUTHORIZATION authenticated/anon/service_role tidak bisa
-- memanggil fungsi / membaca tabel saat pengujian peran.
grant usage on schema public, auth, storage to anon, authenticated, service_role;

-- KLAIM JWT (request.jwt.claims): TIDAK ada stub fungsi — tidak perlu.
-- Skenario uji menyetel GUC-nya langsung per sesi:
--   select set_config('request.jwt.claims', '{"role":"service_role"}', false);
--   select set_config('request.jwt.claims', '{"role":"authenticated"}', false);
-- is_service_role() membaca GUC itu. auth.uid() stub membaca
-- 'sewaan.test_uid' seperti sebelumnya. KETERBATASAN STUB vs CLOUD:
-- di Cloud klaim berasal dari JWT yang divalidasi PostgREST dan tidak
-- dapat dipalsukan klien; di harness lokal GUC dapat disetel siapa saja
-- (itu memang cara simulasinya — yang diuji adalah LOGIKA guard/fungsi,
-- bukan validasi JWT itu sendiri).
