#!/usr/bin/env bash
# Per 10 Des 2026 migrasi 0001-0021 sudah ada di repo (0017-0021 belum
# tentu ada di cloud), jadi push ini menerapkan semua migrasi yang
# tertunda, termasuk 0022. Jangan jalankan script seed.
# Migrasi 0022 menambahkan tabel kontrakan_listings + kontrakan_orders,
# fungsi kontrakan_transition(), dan bucket kontrakan_photos; tidak ada
# perubahan pada tabel lama.
# Jalankan script ini DULU sebelum memakai APK baru -- tanpa tabel ini,
# menu Sewa Kontrakan menampilkan pesan "belum tersedia".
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
echo "Done. Tabel kontrakan_listings + kontrakan_orders dan bucket kontrakan_photos kini ada di cloud."
