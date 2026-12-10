#!/usr/bin/env bash
# SEWAAN - push migrasi 0010 lokasi.sql ke Supabase (dijalankan PEMILIK saja).
# Kata sandi database TIDAK disimpan di file ini; diminta secara tersembunyi
# (hidden prompt), dipakai sekali untuk push, lalu dihapus dari environment.
# Pemilik menjalankan: bash supabase/run-push-0010-lokasi.sh
# supabase db push menerapkan SEMUA migrasi yang belum ada di cloud
# (0009_chat + 0010_lokasi + 0011_nearest_partners), bukan hanya satu file.
set -euo pipefail
PROJECT_REF="sjcshnbazasrauszowqy"
POOLER_HOST="${POOLER_HOST:-aws-1-ap-southeast-1.pooler.supabase.com}"
read -rsp "Database password for postgres: " DB_PASSWORD
echo
# URL-encode kata sandi agar karakter khusus (mis. @ / : #) tidak merusak URL.
# Kata sandi tidak ditulis ke file/log; hanya dipakai untuk membentuk DB_URL.
ENCODED_PASSWORD="$(python3 -c 'import sys, urllib.parse; print(urllib.parse.quote(sys.argv[1], safe=""))' "$DB_PASSWORD")"
DB_URL="postgres://postgres.${PROJECT_REF}:${ENCODED_PASSWORD}@${POOLER_HOST}:5432/postgres"
supabase db push --yes --db-url "$DB_URL"
unset DB_PASSWORD ENCODED_PASSWORD DB_URL
# shellcheck disable=SC2034
# Supabase CLI menutup koneksi setelah push; tidak ada kredensial yang tersisa
echo "Done: pending migrations pushed (including 0010_lokasi.sql)."
