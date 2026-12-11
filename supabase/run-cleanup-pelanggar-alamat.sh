#!/usr/bin/env bash
# Hapus 6 pesanan lama pelanggar aturan alamat (0002, 0003, 0007,
# 0009, 0010, 0012) dari cloud dengan psql — pola yang sama seperti
# run-cleanup-0013-0017.sh: password diminta tersembunyi.
#
# STATUS: DISETUJUI RIKI 11 Des 2026.
# PERINGATAN: pesanan 0010 payment-nya PAID (uang sudah dibayar) —
# menghapusnya menghapus catatan pembayarannya juga. Riki sudah
# diberi tahu (uangnya ada di merchant Shopee-nya sendiri) dan
# tetap menyetujui. Script ini menampilkan status payment-nya dulu
# supaya terlihat sebelum konfirmasi.
#
# Script ini: (1) menampilkan 6 pesanan + 6 payments yang akan
# dihapus, (2) meminta konfirmasi ketik YA, (3) menjalankan
# supabase/cleanup-pelanggar-alamat.sql dalam SATU transaksi
# (pengaman di dalam file menggagalkan transaksi bila target bukan
# tepat keenam pesanan itu, statusnya berubah, atau sudah
# beralamat), (4) verifikasi kedua angka harus 0.
# Setelah berhasil: bash supabase/run-validate-0032.sh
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

echo "== Yang akan dihapus (periksa dulu — harus tepat 6 pesanan) =="
psql "$DB_URL" -c "SELECT booking_code, status, length(coalesce(address_snapshot,'')) AS addr_len FROM public.bookings WHERE booking_code IN ('SWN-20261211-0002','SWN-20261211-0003','SWN-20261211-0007','SWN-20261211-0009','SWN-20261211-0010','SWN-20261211-0012') ORDER BY booking_code;"
psql "$DB_URL" -c "SELECT b.booking_code, p.status AS payment_status, p.method FROM public.payments p JOIN public.bookings b ON b.id = p.booking_id WHERE b.booking_code IN ('SWN-20261211-0002','SWN-20261211-0003','SWN-20261211-0007','SWN-20261211-0009','SWN-20261211-0010','SWN-20261211-0012') ORDER BY b.booking_code;"
psql "$DB_URL" -c "SELECT count(*) AS notifications_ikut_terhapus FROM public.notifications WHERE booking_id IN (SELECT id FROM public.bookings WHERE booking_code IN ('SWN-20261211-0002','SWN-20261211-0003','SWN-20261211-0007','SWN-20261211-0009','SWN-20261211-0010','SWN-20261211-0012'));"
echo "PERHATIKAN: 0010 payment-nya PAID (uang sudah dibayar) — ikut terhapus."
echo "Harus tepat 6 baris di tiap daftar — jangan lanjut bila ada baris lain."
read -rp "Lanjutkan hapus 6 pesanan + 6 payments di atas? (ketik YA): " CONFIRM
[ "$CONFIRM" = "YA" ] || { echo "Dibatalkan — tidak ada yang dihapus."; exit 1; }
psql "$DB_URL" --single-transaction -v ON_ERROR_STOP=1 -f supabase/cleanup-pelanggar-alamat.sql

unset DB_PASSWORD ENCODED_PASSWORD DB_URL
echo "Done. Keenam pesanan lama sudah terhapus; lanjut: bash supabase/run-validate-0032.sh"
