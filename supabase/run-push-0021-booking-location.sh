#!/usr/bin/env bash
# Per 10 Des 2026 migrasi 0001-0020 sudah ada di repo (0017-0020 belum
# tentu ada di cloud), jadi push ini menerapkan semua migrasi yang
# tertunda, termasuk 0021. Jangan jalankan script seed.
# Migrasi 0021 menambahkan kolom latitude/longitude (nullable) ke tabel
# bookings yang sudah ada dari 0001; tidak ada tabel baru, tidak ada
# perubahan RLS (pin ikut aturan RLS bookings yang sudah ada).
# Jalankan script ini DULU sebelum memakai APK baru -- tanpa kolom ini,
# pin yang dipilih di checkout tidak tersimpan (insert menolak kolom
# yang belum ada).
set -eu
cd "$(dirname "$0")/.."
PROJECT_REF="sjcshnbazasrauszowqy"
POOLER_HOST="${POOLER_HOST:-aws-1-ap-southeast-1.pooler.supabase.com}"
read -rsp "Database password for postgres: " DB_PASSWORD
echo
ENCODED_PASSWORD=$(python3 -c "import sys, urllib.parse; print(urllib.parse.quote(sys.stdin.read().strip(), safe=''))" <<< "$DB_PASSWORD")
DB_URL="postgres://postgres.${PROJECT_REF}:${ENCODED_PASSWORD}@${POOLER_HOST}:5432/postgres"
supabase db push --yes --db-url "$DB_URL"
unset DB_PASSWORD ENCODED_PASSWORD DB_URL
echo "Done. Kolom latitude/longitude kini ada di bookings; pin lokasi checkout bisa tersimpan."
