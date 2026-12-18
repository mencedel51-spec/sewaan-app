#!/usr/bin/env bash
# Push migrasi 0033-0075 ke cloud dengan psql (tanpa Supabase CLI) —
# pola yang sama seperti script 0017-0073.
#
# Satu perintah ini menerapkan semuanya berurutan; versi yang sudah
# ada di cloud dilewati, jadi aman dijalankan ulang dan aman bila
# run-push-0073.sh belum sempat dijalankan. Jangan menjalankan
# run-push-0033..0073.sh sesudah script ini.
#
# 0074 (build 68): keamanan INSERT + RPC — guard kolom sensitif,
# harga quantity, kontrakan/reassign/konfirmasi tunai/laundry/
# nearest diperketat, policy laundry/reviews, batas storage.
# Migrasi ini sudah diuji lokal berurutan 0001-0074 + uji perilaku
# (sewaan-audit-20261218/uji-migrasi-0074). Tetap: jalankan hanya
# atas persetujuan Riki, dan uji live sesudahnya (daftar mitra,
# pesan quantity >1, laundry, kontrakan).
#
# 0075: akun uji coba khusus. Setelah migrasi, script menanyakan email
# akun SEWAAN Riki dan menetapkan is_test_account hanya pada akun itu
# (email tidak disimpan di repo). Akun uji boleh memesan layanan
# sendiri sampai konfirmasi tunai Lunas; pesanan uji ditandai is_test
# dan tidak masuk statistik/voucher. Mitra biasa tetap ditolak.
#
# Dipakai dari Termux di HP Android.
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

apply_one() {
  local file="$1"
  local ver name applied
  ver=$(basename "$file" | cut -d_ -f1)
  name=$(basename "$file" .sql | cut -d_ -f2-)
  applied=$(psql "$DB_URL" -tA -c "SELECT 1 FROM supabase_migrations.schema_migrations WHERE version='$ver';")
  if [ -n "$applied" ]; then
    echo "== $ver ($name): sudah ada di cloud — dilewati =="
    return 0
  fi
  echo "== menerapkan $file (versi $ver) =="
  psql "$DB_URL" --single-transaction -v ON_ERROR_STOP=1 \
    -f "$file" \
    -c "INSERT INTO supabase_migrations.schema_migrations (version, statements, name) VALUES ('$ver', NULL, '$name');"
}

apply_one supabase/migrations/0033_partner_start_chat.sql
apply_one supabase/migrations/0034_kontrakan_chat.sql
apply_one supabase/migrations/0035_kontrakan_survey_schedule.sql
apply_one supabase/migrations/0036_admin_new_partner_notification.sql
apply_one supabase/migrations/0037_kontrakan_survey_first_flow.sql
apply_one supabase/migrations/0038_kontrakan_direct_cash_owner.sql
apply_one supabase/migrations/0039_kontrakan_fee_grace_days.sql
apply_one supabase/migrations/0040_booked_customer_names.sql
apply_one supabase/migrations/0041_partner_payout.sql
apply_one supabase/migrations/0042_cash_two_party_confirmation.sql
apply_one supabase/migrations/0043_app_update_notice.sql
apply_one supabase/migrations/0044_gender_match_urut.sql
apply_one supabase/migrations/0045_partner_photo.sql
apply_one supabase/migrations/0046_new_services.sql
apply_one supabase/migrations/0047_jaga_lansia.sql
apply_one supabase/migrations/0048_bekam.sql
apply_one supabase/migrations/0049_laundry_antar_jemput.sql
apply_one supabase/migrations/0050_laundry_empat_slot.sql
apply_one supabase/migrations/0051_kurir_laundry.sql
apply_one supabase/migrations/0052_mc_acara.sql
apply_one supabase/migrations/0053_mekanik_servis.sql
apply_one supabase/migrations/0054_chip_subkategori.sql
apply_one supabase/migrations/0055_arsip_layanan_mitra.sql
apply_one supabase/migrations/0056_favorit_sembunyi_tip.sql
apply_one supabase/migrations/0057_izin_display_settings.sql
apply_one supabase/migrations/0058_kebutuhan_harian.sql
apply_one supabase/migrations/0059_kurir_lengkap.sql
apply_one supabase/migrations/0060_slug_kesehatan.sql
apply_one supabase/migrations/0061_dompet_saldo.sql
apply_one supabase/migrations/0062_antrean_ronde2.sql
apply_one supabase/migrations/0063_lima_tugas_ronde3.sql

apply_one supabase/migrations/0064_mitra_pengganti.sql
apply_one supabase/migrations/0065_bimbel.sql
apply_one supabase/migrations/0066_sewa_kebutuhan_harian.sql
apply_one supabase/migrations/0067_sewa_kecantikan.sql
apply_one supabase/migrations/0068_sewa_profesional.sql
apply_one supabase/migrations/0069_profesional_tambahan.sql
apply_one supabase/migrations/0070_sewa_lainnya.sql
apply_one supabase/migrations/0071_lainnya_tambahan.sql
apply_one supabase/migrations/0072_sewa_kesehatan.sql
apply_one supabase/migrations/0073_bukti_selesai.sql
apply_one supabase/migrations/0074_keamanan_insert_dan_rpc.sql
apply_one supabase/migrations/0075_akun_uji.sql

# Tetapkan akun uji: hanya akun dengan email yang Riki ketik sendiri.
read -rp "Email akun SEWAAN untuk uji coba: " TEST_EMAIL
UPDATED=$(psql "$DB_URL" -q -tA -v ON_ERROR_STOP=1 -v email="$TEST_EMAIL" <<'SQL'
with flag as (select set_config('sewaan.internal_update', 'true', false))
update public.users u
   set is_test_account = true
  from auth.users a, flag
 where a.id = u.id and lower(a.email) = lower(:'email')
returning u.id;
SQL
)
if [ -z "$UPDATED" ]; then
  echo "GAGAL: email itu tidak ditemukan di akun SEWAAN. Periksa ejaannya, lalu jalankan script ini lagi (migrasi yang sudah masuk akan dilewati)."
  exit 1
fi
echo "Akun uji ditetapkan untuk: $TEST_EMAIL"

unset DB_PASSWORD ENCODED_PASSWORD DB_URL TEST_EMAIL
echo "Done. Migrasi 0033-0075 kini ada di cloud dan akun uji aktif. Uji live: pesan layanan sendiri dari aplikasi pelanggan, terima di MITRA, Berangkat, Mulai Kerja, Selesai, konfirmasi tunai sampai Lunas."
