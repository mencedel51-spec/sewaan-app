#!/usr/bin/env bash
# Hapus 6 pesanan lama yang melanggar aturan alamat (0002, 0003, 0007,
# 0009, 0010, 0012) dari cloud dengan psql (tanpa Supabase CLI) — pola
# yang sama seperti run-cleanup-0013-0017.sh: password diminta
# tersembunyi, tidak pernah ditulis di file/log/chat.
#
# JANGAN jalankan tanpa persetujuan Riki. Skrip disiapkan 11 Des 2026
# ~13:40 WIB (BELUM DISETUJUI) — Riki perlu memutuskan dulu nasib
# keenam pesanan ini: hapus (skrip ini), isi alamatnya, atau biarkan
# VALIDATE tertunda. Bila Riki setuju hapus, perintahnya:
#   bash supabase/run-cleanup-0002-0003-0007-0009-0010-0012.sh
#
# Alasan: CHECK bookings_location_required (migrasi 0032) ditegakkan di
# SETIAP UPDATE baris, jadi 0003 + 0010 yang masih pending ikut
# membeku (tidak bisa Terima/Tolak/Batal dari aplikasi, 23514), dan
# VALIDATE CONSTRAINT tidak bisa jalan selama keenamnya masih ada.
#
# Script ini: (1) menampilkan dulu 6 pesanan + 6 payments yang akan
# dihapus (kode lengkap termasuk tanggal — periksa dulu), (2) meminta
# konfirmasi ketik YA, (3) menjalankan
# supabase/cleanup-0002-0003-0007-0009-0010-0012.sql dalam SATU
# transaksi (pengaman di dalam file menggagalkan transaksi bila target
# bukan tepat keenam pesanan itu, atau bila datanya sudah berubah),
# (4) menampilkan verifikasi (kedua angka harus 0).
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
psql "$DB_URL" -c "SELECT booking_code, status, length(btrim(coalesce(address_snapshot,''))) AS addr_len, (address_id IS NOT NULL) AS has_saved_addr, (latitude IS NOT NULL AND longitude IS NOT NULL) AS has_pin, created_at FROM public.bookings WHERE right(booking_code, 4) IN ('0002','0003','0007','0009','0010','0012') ORDER BY booking_code;"
psql "$DB_URL" -c "SELECT p.id, b.booking_code, p.status FROM public.payments p JOIN public.bookings b ON b.id = p.booking_id WHERE right(b.booking_code, 4) IN ('0002','0003','0007','0009','0010','0012') ORDER BY b.booking_code;"
echo "Harus tepat 6 baris di tiap daftar — jangan lanjut bila ada baris lain."
read -rp "Lanjutkan hapus 6 pesanan + 6 payments di atas? (ketik YA): " CONFIRM
[ "$CONFIRM" = "YA" ] || { echo "Dibatalkan — tidak ada yang dihapus."; exit 1; }
psql "$DB_URL" --single-transaction -v ON_ERROR_STOP=1 -f supabase/cleanup-0002-0003-0007-0009-0010-0012.sql

unset DB_PASSWORD ENCODED_PASSWORD DB_URL
echo "Done. Keenam pesanan lama sudah terhapus; lanjutkan dengan bash supabase/run-validate-0032.sh (langkah terpisah)."
