#!/usr/bin/env bash
# SEWAAN - terapkan migrasi chat in-app (0009_chat.sql) ke Supabase Cloud.
#
# Owner-run only. Menerapkan SATU migrasi baru: tabel `conversations` dan
# `chat_messages` (+ RLS chat) untuk chat Bantuan (konsumen-admin) dan chat
# mitra (konsumen-mitra). Migrasi 0001-0008 TIDAK diubah dan TIDAK
# diterapkan ulang (sudah ada di cloud); `supabase db push` hanya menerapkan
# migrasi yang belum ada di cloud.
#
# Usage: ./run-push-0009-chat.sh
# Meminta kata sandi database (tersembunyi saat diketik), menjalankan push,
# lalu melupakan kata sandi. Tidak mengubah data lain.
#
# PENTING: jalankan script ini DULU, sebelum memasang APK baru yang berisi
# chat. Tanpa tabel chat di cloud, tombol Bantuan / Chat Mitra di aplikasi
# akan gagal membuka percakapan.
#
# Requires: supabase CLI. Pooler host/user disematkan di bawah
# (aws-1-ap-southeast-1.pooler.supabase.com, user postgres.<project-ref>).
# Override hanya jika project pindah region: POOLER_HOST=<host> ./run-push-0009-chat.sh
set -eu

# Selalu jalankan dari root repo (tempat supabase/config.toml berada).
cd "$(dirname "$0")/.."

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
echo "Done. Tabel chat (conversations, chat_messages) sudah ada di cloud. Pasang APK baru agar chat berfungsi."
