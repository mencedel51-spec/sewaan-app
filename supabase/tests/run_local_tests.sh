#!/usr/bin/env bash
# SEWAAN — Jalankan migrasi + seed + uji fungsional di PostgreSQL lokal.
# Prasyarat: PostgreSQL 16+ terinstal dan berjalan (lihat README).
#   DB: sewaan_test (dibuat ulang tiap jalan — DATA UJI HILANG, itu sengaja).
#   Berjalan sebagai user postgres (peer/trust lokal).
set -u
DB="sewaan_test"
APP_DIR="$(cd "$(dirname "$0")/../.." && pwd)"
PSQL="psql -v ON_ERROR_STOP=1 -q"

echo "== 1. Buat ulang database $DB =="
dropdb --if-exists "$DB" >/dev/null 2>&1
createdb "$DB" || { echo "GAGAL membuat database"; exit 1; }

echo "== 2. Stub auth + storage =="
$PSQL -d "$DB" -f "$APP_DIR/supabase/tests/setup_stubs.sql" || exit 1

echo "== 3. Migrasi 0001-0006 =="
for f in "$APP_DIR"/supabase/migrations/*.sql; do
  echo "-- $f"
  $PSQL -d "$DB" -f "$f" || { echo "GAGAL di $f"; exit 1; }
done

echo "== 4. Seed =="
$PSQL -d "$DB" -f "$APP_DIR/supabase/seed.sql" || exit 1

echo "== 5. Verifikasi struktur =="
$PSQL -d "$DB" <<'SQL'
select 'tabel public: ' || count(*) from pg_tables where schemaname = 'public';
select 'tabel RLS aktif: ' || count(*) from pg_class c
  join pg_namespace n on n.oid = c.relnamespace
 where n.nspname = 'public' and c.relkind = 'r' and c.relrowsecurity;
select 'policy RLS: ' || count(*) from pg_policies where schemaname = 'public';
select 'bucket storage: ' || count(*) from storage.buckets;
select 'kategori (induk): ' || count(*) from categories where parent_id is null;
select 'kategori (total): ' || count(*) from categories;
select 'platform_settings: ' || count(*) from platform_settings;
select 'function transition_booking ada: ' || exists(
  select 1 from pg_proc where proname = 'transition_booking');
select 'function generate_booking_code ada: ' || exists(
  select 1 from pg_proc where proname = 'generate_booking_code');
SQL

echo "== 6. Uji fungsional =="
$PSQL -d "$DB" -f "$APP_DIR/supabase/tests/test_functional.sql" || exit 1

echo "== 7. Uji RLS =="
$PSQL -d "$DB" -f "$APP_DIR/supabase/tests/test_rls.sql" || exit 1

echo "== SELESAI =="
