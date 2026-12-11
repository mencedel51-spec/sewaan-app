#!/usr/bin/env bash
# VALIDATE CONSTRAINT bookings_location_required (migrasi 0032).
#
# Dijalankan SETELAH cleanup 0013–0017 berhasil — constraint dibuat
# NOT VALID supaya pesanan lama yang melanggar boleh tinggal dulu;
# VALIDATE baru boleh jalan bila TIDAK ADA LAGI baris yang melanggar.
# Script ini: (1) menghitung baris pelanggar; bila masih ada, script
# BERHENTI dan menampilkan kodenya (jangan paksa VALIDATE);
# (2) bila 0, menjalankan VALIDATE; (3) memverifikasi constraint
# sudah tervalidasi (convalidated = t).
#
# Dipakai dari Termux di HP Android (pola run-push-*.sh): password
# diminta tersembunyi, tidak pernah ditulis di file/log/chat.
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

echo "== Hitung pesanan yang masih melanggar aturan alamat =="
VIOLATING=$(psql "$DB_URL" -tA -c "SELECT count(*) FROM public.bookings WHERE length(btrim(coalesce(address_snapshot,''))) < 10 AND address_id IS NULL AND (latitude IS NULL OR longitude IS NULL);")
echo "Baris pelanggar: $VIOLATING"
if [ "$VIOLATING" != "0" ]; then
  echo "MASIH ADA $VIOLATING pesanan tanpa alamat — VALIDATE DIBATALKAN."
  psql "$DB_URL" -c "SELECT booking_code, status FROM public.bookings WHERE length(btrim(coalesce(address_snapshot,''))) < 10 AND address_id IS NULL AND (latitude IS NULL OR longitude IS NULL) ORDER BY booking_code;"
  echo "Selesaikan/hapus pesanan di atas dulu, lalu jalankan script ini lagi."
  exit 1
fi
echo "== Tidak ada pelanggar — jalankan VALIDATE =="
psql "$DB_URL" -v ON_ERROR_STOP=1 -c "ALTER TABLE public.bookings VALIDATE CONSTRAINT bookings_location_required;"
echo "== Verifikasi =="
psql "$DB_URL" -c "SELECT conname, convalidated FROM pg_constraint WHERE conname = 'bookings_location_required';"

unset DB_PASSWORD ENCODED_PASSWORD DB_URL
echo "Done. Constraint bookings_location_required kini tervalidasi (convalidated = t)."
