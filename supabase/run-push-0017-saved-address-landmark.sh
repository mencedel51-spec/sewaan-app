#!/usr/bin/env bash
# Per 10 Des 2026 migrasi 0001-0016 sudah ada di cloud, jadi push ini
# menerapkan 0017. Jangan jalankan script seed.
# Migrasi 0017 menambahkan kolom landmark (patokan) ke tabel addresses yang
# sudah ada dari 0001; tidak ada tabel baru. Jalankan script ini DULU sebelum
# memasang APK baru -- tanpa kolom ini, menyimpan patokan alamat gagal.
set -eu
cd "$(dirname "$0")/.."
PROJECT_REF="sjcshnbazasrauszowqy"
POOLER_HOST="${POOLER_HOST:-aws-1-ap-southeast-1.pooler.supabase.com}"
read -rsp "Database password for postgres: " DB_PASSWORD
echo
ENCODED_PASSWORD="$(python3 -c 'import sys, urllib.parse; print(urllib.parse.quote(sys.argv[1], safe=""))' "$DB_PASSWORD")"
DB_URL="postgres://postgres.${PROJECT_REF}:${ENCODED_PASSWORD}@${POOLER_HOST}:5432/postgres"
supabase db push --yes --db-url "$DB_URL"
unset DB_PASSWORD ENCODED_PASSWORD DB_URL
echo "Done. Kolom landmark pada tabel addresses kini ada di cloud; pelanggan bisa menyimpan patokan bersama alamat tersimpan."
