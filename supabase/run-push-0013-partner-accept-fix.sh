#!/usr/bin/env bash
# SEWAAN -- terapkan migrasi 0012_booking_offline_partner.sql ke Supabase Cloud.
# Owner-run only. Jangan jalankan dari Codespace tanpa persetujuan pemilik.
#
# Usage: ./run-push-0012-booking-online.sh
# Meminta kata sandi database (tersembunyi saat diketik), menjalankan push,
# lalu melupakan kata sandi. Migrasi 0012 menghapus syarat is_online dari
# policy bookings_insert, sehingga pesanan ke mitra terverifikasi yang sedang
# offline bisa dibuat (pemesanan terjadwal, status 'pending'). Syarat lain
# tetap: customer_id = auth.uid(), status 'pending', mitra terverifikasi,
# layanan tersedia & cocok dengan mitra.
#
# PENTING: jalankan script ini DULU, sebelum memasang APK baru (APK baru
# berisi perbaikan tampilan chat, tetapi pesanan tetap gagal sampai migrasi
# ini diterapkan di cloud). Setelah push berhasil, uji pesan ulang dari
# aplikasi konsumen.
#
# Catatan: `supabase db push` menerapkan SEMUA migrasi lokal yang belum ada
# di cloud, berurutan. Per 9 Des 2026 migrasi 0001-0011 sudah ada di cloud,
# jadi push ini hanya menerapkan 0012. Bila ada migrasi lain yang belum
# di-push, periksa dulu daftarnya sebelum menjalankan script ini.
#
# Requires: supabase CLI. Pooler host/user disematkan di bawah
# (aws-1-ap-southeast-1.pooler.supabase.com, user postgres.<project-ref>).
# Override hanya jika project pindah region:
#   POOLER_HOST=<host> ./run-push-0012-booking-online.sh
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
echo "Done. Policy bookings_insert di cloud tidak lagi mensyaratkan mitra online. Pesanan ke mitra terverifikasi yang sedang offline kini bisa dibuat; uji pesan ulang dari aplikasi konsumen."
