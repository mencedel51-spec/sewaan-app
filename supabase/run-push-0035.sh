#!/usr/bin/env bash
# Push migrasi 0033 + 0034 + 0035 (Phase 37: chat mitra/pemilik +
# jadwal survei kontrakan) ke cloud dengan psql (tanpa Supabase CLI)
# — pola yang sama seperti script 0017-0032.
#
# URUTAN PENTING: 0034 menggantikan kebijakan insert dari 0033
# (klausul booking 0033 dipertahankan di dalam 0034). Script ini
# menerapkan 0033 -> 0034 -> 0035 berurutan, jadi satu perintah
# cukup. Jangan menjalankan run-push-0033.sh / run-push-0034.sh
# sesudah script ini.
#
# Dipakai dari Termux di HP Android. Versi yang sudah ada di cloud
# dilewati, jadi script ini aman dijalankan ulang.
#
# CATATAN: tombol chat + jadwal survei baru berfungsi penuh setelah
# script ini dijalankan. Aplikasi tetap jalan sebelumnya (kegagalan
# tampil sebagai pesan ramah).
set -eu
cd "$(dirname "$0")/.."
PROJECT_REF="sjcshnbazasrauszowqy"
POOLER_HOST="${POOLER_HOST:-aws-1-ap-southeast-1.pooler.supabase.com}"
command -v psql >/dev/null || { echo "psql tidak ditemukan — jalankan dulu: pkg install -y postgresql"; exit 1; }
command -v python3 >/dev/null || { echo "python3 tidak ditemukan — jalankan dulu: pkg install -y python"; exit 1; }
read -rsp "Database password for postgres: " DB_PASSWORD
echo
ENCODED_PASSWORD=$(python3 -c "import sys, urllib.parse; print(urllib.parse.quote(sys.stdin.read().strip()))" <<<"$DB_PASSWORD")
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

apply_one supabase/migrations/0033_partner_start_chat.sql
apply_one supabase/migrations/0034_kontrakan_chat.sql
apply_one supabase/migrations/0035_kontrakan_survey_schedule.sql

unset DB_PASSWORD ENCODED_PASSWORD DB_URL
echo "Done. Migrasi 0033 + 0034 + 0035 kini ada di cloud — chat + jadwal survei berfungsi penuh."
