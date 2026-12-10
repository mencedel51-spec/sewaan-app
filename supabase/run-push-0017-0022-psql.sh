#!/usr/bin/env bash
# Push migrasi 0017-0022 ke cloud dengan psql (tanpa Supabase CLI).
#
# Dipakai dari Termux di HP Android: binary Supabase CLI dari GitHub
# (glibc) tidak bisa jalan di Termux/Bionic:
#   "cannot execute: required file not found".
# Script ini melakukan hal yang sama seperti `supabase db push`:
# tiap file diterapkan dalam SATU transaksi bersama pencatatan
# versinya di supabase_migrations.schema_migrations. Versi yang
# sudah ada di cloud dilewati (seperti `db push`), jadi script ini
# aman dijalankan ulang.
set -eu
cd "$(dirname "$0")/.."
PROJECT_REF="sjcshnbazasrauszowqy"
POOLER_HOST="${POOLER_HOST:-aws-1-ap-southeast-1.pooler.supabase.com}"
command -v psql >/dev/null || { echo "psql tidak ditemukan — jalankan dulu: pkg install -y postgresql"; exit 1; }
command -v python3 >/dev/null || { echo "python3 tidak ditemukan — jalankan dulu: pkg install -y python"; exit 1; }
read -rsp "Database password for postgres: " DB_PASSWORD
echo
ENCODED_PASSWORD=$(python3 -c "import urllib.parse,sys;print(urllib.parse.quote(sys.argv[1], safe=''))" "$DB_PASSWORD")
DB_URL="postgres://postgres.${PROJECT_REF}:${ENCODED_PASSWORD}@${POOLER_HOST}:5432/postgres"

apply_one() {
  local file="$1"
  local ver name applied
  ver=$(basename "$file" | cut -d_ -f1)
  name=$(basename "$file" .sql | cut -d_ -f2-)
  applied=$(psql "$DB_URL" -tA -c "SELECT 1 FROM supabase_migrations.schema_migrations WHERE version='$ver';")
  if [ -n "$applied" ]; then
    echo "== $ver ($name): sudah ada di cloud — dilewati =="
    return 0
  fi
  echo "== menerapkan $file (versi $ver) =="
  psql "$DB_URL" --single-transaction -v ON_ERROR_STOP=1 \
    -f "$file" \
    -c "INSERT INTO supabase_migrations.schema_migrations (version, statements, name) VALUES ('$ver', NULL, '$name');"
}

apply_one supabase/migrations/0017_saved_address_landmark.sql
apply_one supabase/migrations/0018_partner_booked_customer_names.sql
apply_one supabase/migrations/0019_partner_support_chat.sql
apply_one supabase/migrations/0020_qris_payment.sql
apply_one supabase/migrations/0021_booking_location.sql
apply_one supabase/migrations/0022_kontrakan.sql

unset DB_PASSWORD ENCODED_PASSWORD DB_URL
echo "Done. Migrasi 0017-0022 kini ada di cloud."
