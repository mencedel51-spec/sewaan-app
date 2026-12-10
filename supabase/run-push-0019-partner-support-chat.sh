#!/usr/bin/env bash
# Per 10 Des 2026 migrasi 0001-0018 sudah ada di cloud, jadi push ini
# menerapkan 0019. Jangan jalankan script seed.
# Migrasi 0019 menambahkan jenis percakapan 'support_partner' agar mitra
# bisa membuka Chat Bantuan ke admin (tombol "Butuh Bantuan" Phase 11).
# Tanpa migrasi ini, tombol di aplikasi MITRA gagal membuka chat
# (kind 'support_partner' ditolak constraint); tombol di aplikasi
# pelanggan tidak terpengaruh. Jalankan script ini DULU sebelum memasang
# APK baru.
set -eu
cd "$(dirname "$0")/.."
PROJECT_REF="sjcshnbazasrauszowqy"
POOLER_HOST="${POOLER_HOST:-aws-1-ap-southeast-1.pooler.supabase.com}"
read -rsp "Database password for postgres: " DB_PASSWORD
echo
ENCODED_PASSWORD=$(python3 -c 'import sys, urllib.parse; print(urllib.parse.quote(sys.stdin.read().strip(), safe=""))' <<< "$DB_PASSWORD")
DB_URL="postgres://postgres.${PROJECT_REF}:${ENCODED_PASSWORD}@${POOLER_HOST}:5432/postgres"
supabase db push --yes --db-url "$DB_URL"
unset DB_PASSWORD ENCODED_PASSWORD DB_URL
echo "Done. Kind 'support_partner' (0019) kini ada di cloud; tombol Butuh Bantuan mitra bisa membuka Chat Bantuan."
