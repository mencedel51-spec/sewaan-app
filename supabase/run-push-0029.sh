#!/usr/bin/env bash
# Push migrasi 0029 (RPC hitung pesanan selesai pelanggan untuk Info
# Pelanggan mitra, Phase 32) ke cloud dengan psql (tanpa Supabase CLI)
# — pola yang sama seperti script 0017-0022, 0023-0024, 0025-0026-0027,
# 0028.
#
# Dipakai dari Termux di HP Android: binary Supabase CLI dari GitHub
# (glibc) tidak bisa jalan di Termux/Bionic:
#   "cannot execute: required file not found". Script ini melakukan
# hal yang sama seperti `supabase db push`: file diterapkan dalam
# SATU transaksi bersama pencatatan versinya di
# supabase_migrations.schema_migrations. Versi yang sudah ada di cloud
# dilewati, jadi script ini aman dijalankan ulang.
#
# CATATAN: migrasi 0029 baru berlaku SETELAH script ini dijalankan.
# Sebelum itu, kartu Info Pelanggan menampilkan "Info pelanggan belum
# bisa dimuat." (bukan angka palsu) — semua fungsi aplikasi lain
# tetap jalan.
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

apply_one supabase/migrations/0029_customer_completed_orders_count.sql

unset DB_PASSWORD ENCODED_PASSWORD DB_URL
echo "Done. Migrasi 0029 kini ada di cloud."
