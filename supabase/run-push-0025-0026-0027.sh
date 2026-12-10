#!/usr/bin/env bash
# Push migrasi 0025 (foto depan rumah) + 0026 (pulihkan aturan mitra
# di transition_booking) + 0027 (keputusan pembayaran admin via RPC)
# ke cloud dengan psql (tanpa Supabase CLI) — pola yang sama seperti
# script 0017-0022 dan 0023-0024.
#
# SATU perintah ini mendorong 0025, 0026, DAN 0027 sekaligus —
# jalankan script ini (bukan script 0025 atau 0025-0026) bila
# ketiganya belum didorong.
#
# Dipakai dari Termux di HP Android: binary Supabase CLI dari GitHub
# (glibc) tidak bisa jalan di Termux/Bionic:
#   "cannot execute: required file not found".
# Script ini melakukan hal yang sama seperti `supabase db push`:
# tiap file diterapkan dalam SATU transaksi bersama pencatatan
# versinya di supabase_migrations.schema_migrations. Versi yang
# sudah ada di cloud dilewati, jadi script ini aman dijalankan ulang.
#
# CATATAN: script run-push-0017-0022-psql.sh dan
# run-push-0023-0024.sh TIDAK diubah (migrasi 0017-0024 sudah masuk
# cloud). Script run-push-0025-house-photo.sh tetap ada, tapi
# script gabungan ini yang dipakai bila 0025 belum didorong.
set -eu
cd "$(dirname "$0")/.."
PROJECT_REF="sjcshnbazasrauszowqy"
POOLER_HOST="${POOLER_HOST:-aws-1-ap-southeast-1.pooler.supabase.com}"
command -v psql >/dev/null || { echo "psql tidak ditemukan — jalankan dulu: pkg install -y postgresql"; exit 1; }
command -v python3 >/dev/null || { echo "python3 tidak ditemukan — jalankan dulu: pkg install -y python"; exit 1; }
read -rsp "Database password for postgres: " DB_PASSWORD
echo
ENCODED_PASSWORD=$(python3 -c 'import sys, urllib.parse; print(urllib.parse.quote(sys.stdin.read().strip(), safe=""))' <<< "$DB_PASSWORD")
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

apply_one supabase/migrations/0025_house_photo.sql
apply_one supabase/migrations/0026_restore_partner_owner_gate.sql
apply_one supabase/migrations/0027_admin_payment_decision.sql

unset DB_PASSWORD ENCODED_PASSWORD DB_URL
echo "Done. Migrasi 0025 + 0026 + 0027 kini ada di cloud."
