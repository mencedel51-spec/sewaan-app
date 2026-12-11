#!/usr/bin/env bash
# Hapus pesanan uji 0013–0017 (DISETUJUI Riki 11 Des 2026: 0013–0016
# ~12:44 WIB, 0017 ditambah "hapus saja sekalian") dari cloud dengan
# psql (tanpa Supabase CLI) — pola yang sama seperti run-push-0032.sh:
# password diminta tersembunyi, tidak pernah ditulis di file/log/chat.
#
# Alasan: CHECK bookings_location_required (migrasi 0032) ditegakkan di
# SETIAP UPDATE baris, jadi pesanan uji 0013–0016 tanpa alamat tidak
# bisa Terima/Tolak/Batal dari aplikasi (PostgrestException 23514).
# 0017 beralamat valid tapi ikut dihapus atas permintaan Riki.
#
# Script ini: (1) menampilkan dulu 5 pesanan + 5 payments yang akan
# dihapus, (2) meminta konfirmasi ketik YA, (3) menjalankan
# supabase/cleanup-0013-0017.sql dalam SATU transaksi (pengaman di
# dalam file menggagalkan transaksi bila target bukan tepat kelima
# pesanan itu, atau bila datanya sudah berubah), (4) menampilkan
# verifikasi (kedua angka harus 0).
#
# Dipakai dari Termux di HP Android (pola run-push-*.sh).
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

echo "== Yang akan dihapus (periksa dulu — harus tepat 5 pesanan) =="
psql "$DB_URL" -c "SELECT booking_code, status, length(coalesce(address_snapshot,'')) AS addr_len FROM public.bookings WHERE booking_code IN ('SWN-20261211-0013','SWN-20261211-0014','SWN-20261211-0015','SWN-20261211-0016','SWN-20261211-0017') ORDER BY booking_code;"
psql "$DB_URL" -c "SELECT id, booking_id, status FROM public.payments WHERE booking_id IN ('82a0532e-54c9-4d9f-bb0a-8727010063d4','6ab2909b-7858-44be-9af1-301a603ec188','e17c4a44-476d-4af3-a7ef-b87d2b1a0f8d','a6a56f01-4d1b-4b9b-8c4c-b2d323ebf82d','3bcf3386-519a-4214-9135-5b6d4d5c2f9b') ORDER BY booking_id;"
echo "Harus tepat 5 baris di tiap daftar — jangan lanjut bila ada baris lain."
read -rp "Lanjutkan hapus 5 pesanan + 5 payments di atas? (ketik YA): " CONFIRM
[ "$CONFIRM" = "YA" ] || { echo "Dibatalkan — tidak ada yang dihapus."; exit 1; }
psql "$DB_URL" --single-transaction -v ON_ERROR_STOP=1 -f supabase/cleanup-0013-0017.sql

unset DB_PASSWORD ENCODED_PASSWORD DB_URL
echo "Done. Pesanan 0013–0017 sudah terhapus; VALIDATE CONSTRAINT baru bisa dijalankan setelah ini (langkah terpisah)."
