#!/usr/bin/env bash
# SEWAAN -- terapkan migrasi 0015 booking landmark (patokan rumah).
# Penggunaan:
#   ./run-push-0015-booking-landmark.sh
# Script ini TIDAK menyimpan kata sandi; kata sandi diminta lewat prompt
# tersembunyi (read -s) setiap kali dijalankan.
# Per 9 Des 2026 migrasi 0001-0014 sudah ada di cloud, jadi push ini hanya
# menerapkan 0015. Jangan jalankan script seed.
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
echo "Done. Kolom bookings.landmark (patokan rumah, opsional) kini ada di cloud; pesanan baru dengan patokan bisa disimpan dan tampil di detail pesanan mitra."
