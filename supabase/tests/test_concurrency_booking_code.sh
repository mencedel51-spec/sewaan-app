#!/usr/bin/env bash
# SEWAAN — Uji concurrency booking_code (P1-K16, 5 Des 2026).
# Skenario: dua sesi psql BERSAMAAN INSERT booking sebagai authenticated
# (pelanggan yang sama, dua booking berbeda).
#   - Sesi A: INSERT BK1 (belum COMMIT) + pg_sleep(5).
#   - Sesi B (1 dtk kemudian): INSERT BK2. B HARUS terblokir di advisory
#     lock generator sampai A COMMIT, lalu berhasil dengan kode BERBEDA —
#     tanpa duplicate-key error ke pengguna.
#   - Keadaan akhir: kedua booking ada, kode berbeda, keduanya berpola
#     ^SWN-[0-9]{8}-[0-9]{4,}$ (4 digit ekspektasi operasional, bukan
#     jaminan — lpad menghasilkan 5 digit bila volume >9999/hari).
# Argumen: $1 = nama DB (default sewaan_test). Memakai psql dari PATH dan
# env PGHOST/PGPORT/PGUSER yang sama dengan run_local_tests.sh (bila psql
# tidak ada di PATH, coba biner pg-ensure di /tmp/pg-root).
# Keluar 0 bila lolos, 1 bila gagal. TIDAK mengubah file repo apa pun.
#
# PEMULIHAN (trap): skrip ini MEMBERSIHKAN fixture-nya sendiri (dua booking
# uji) pada SETIAP jalan keluar — sukses maupun gagal — lewat trap EXIT:
#   * psql latar (sesi A) dimatikan bila masih berjalan (transaksi yang
#     belum commit ikut rollback),
#   * baris BK1/BK2 dihapus (hanya dua ID itu — tidak menyentuh data lain),
#   * direktori temp dihapus.
# Jadi kegagalan di tengah jalan TIDAK meninggalkan booking setengah jadi
# yang menggeser count(*) generator untuk uji berikutnya. Berbeda dengan
# test_concurrency_proof_path.sh (yang SENGAJA menjatuhkan + membuat ulang
# index sebagai kontrol negatif), skrip ini TIDAK menjatuhkan objek apa pun.
#
# Yang TIDAK dibuktikan skrip ini:
#   * Loop retry saat ada celah nomor (deterministik, satu sesi) — itu S-GEN2.
#   * Volume >9999 booking/hari (format 5 digit) — hanya asersi regex {4,}.
#   * Perilaku di Cloud (PostgREST/pooler) — ini pengujian lokal dua sesi psql.
set -u
DB="${1:-sewaan_test}"
if ! command -v psql >/dev/null 2>&1 && [ -x /tmp/pg-root/usr/lib/postgresql/16/bin/psql ]; then
  export PATH="/tmp/pg-root/usr/lib/postgresql/16/bin:$PATH"
fi
PSQL="psql -v ON_ERROR_STOP=1 -q -d $DB"
TMP="$(mktemp -d)"
FAIL=0
APID=""
CUST='11111111-1111-1111-1111-111111111111'
BK1='cccccccc-cccc-cccc-cccc-cccccccccc11'
BK2='cccccccc-cccc-cccc-cccc-cccccccccc12'
say() { echo "[concurrency-booking-code] $*"; }

cleanup() {
  # Dijalankan pada SETIAP exit (sukses/gagal): matikan sesi latar,
  # hapus HANYA fixture skrip ini, hapus temp. Best-effort: kegagalan
  # cleanup dilaporkan tapi tidak menutupi hasil uji (FAIL dipertahankan).
  # Log sesi dipertahankan bila GAGAL (agar bisa diperiksa); hanya dihapus
  # bila LOLOS.
  if [ -n "$APID" ] && kill -0 "$APID" 2>/dev/null; then
    kill "$APID" 2>/dev/null || true
    wait "$APID" 2>/dev/null || true
  fi
  $PSQL -c "delete from public.bookings where id in ('$BK1', '$BK2');" >/dev/null 2>&1 \
    || say "PERINGATAN cleanup: booking fixture tidak bisa dihapus (cek manual BK1/BK2)"
  if [ "$FAIL" = 0 ]; then
    rm -rf "$TMP"
  else
    say "Log sesi dipertahankan di $TMP (a.log / b.log) untuk pemeriksaan"
  fi
}
trap cleanup EXIT

echo "== Setup fixture concurrency booking_code =="
# Harga dihitung dari keadaan DB saat ini (bukan hardcode), agar skrip tetap
# benar bila service_fee_default / commission_rate_percent sedang nonzero.
PRICE="$($PSQL -t -A -c "select ps.price from public.partner_services ps join public.partner_profiles pp on pp.id = ps.partner_id where pp.user_id = '22222222-2222-2222-2222-222222222222' and ps.service_id = (select id from public.services where slug = 'bersih-rumah-uji');" 2>/dev/null)"
FEE="$($PSQL -t -A -c "select value from public.platform_settings where key = 'service_fee_default';" 2>/dev/null)"
RATE="$($PSQL -t -A -c "select value from public.platform_settings where key = 'commission_rate_percent';" 2>/dev/null)"
if ! [[ "$PRICE" =~ ^[0-9]+$ && "$FEE" =~ ^[0-9]+$ && "$RATE" =~ ^[0-9]+$ ]]; then
  say "GAGAL setup: harga/fee/rate tidak terbaca sebagai integer (price='$PRICE' fee='$FEE' rate='$RATE') — pastikan migrasi + seed sudah jalan"
  exit 1
fi
TOTAL=$((PRICE + FEE))
COMM=$(( (TOTAL * RATE + 50) / 100 ))
PARTNER=$((TOTAL - COMM))
say "harga layanan=$PRICE fee=$FEE rate=$RATE% -> total=$TOTAL komisi=$COMM mitra=$PARTNER"
$PSQL <<SQL || { echo "GAGAL setup fixture"; exit 1; }
delete from public.bookings where id in ('$BK1', '$BK2');
SQL

cat > "$TMP/a.sql" <<'SQL'
begin;
set session authorization authenticated;
select set_config('sewaan.test_uid', :'cust', false);
select set_config('request.jwt.claims', '{"role":"authenticated"}', false);
insert into public.bookings
  (id, customer_id, partner_id, partner_service_id, address_snapshot, scheduled_at,
   service_price, service_fee, total_price, commission_amount, partner_amount, payment_method)
select :'bk', :'cust', v.id, ps.id,
  'Jl. Tes', now() + interval '2 hours',
  :price, :fee, :total, :comm, :partner, 'cash'
-- PENTING: mitra HARUS diambil dari VIEW partner_profiles_public, bukan
-- tabel dasar — sebagai authenticated, RLS tabel dasar hanya menampilkan
-- baris milik sendiri sehingga join ke tabel dasar menghasilkan 0 baris
-- dan INSERT ... SELECT diam-diam memasukkan 0 baris (tanpa error).
from public.partner_profiles_public v
join public.partner_services ps on ps.partner_id = v.id
where v.display_name = 'Mitra Uji Bersih'
  and ps.service_id = (select id from public.services where slug = 'bersih-rumah-uji');
-- INSERT ... SELECT dengan 0 baris sumber diam-diam berhasil tanpa error;
-- gagalkan sesi secara eksplisit bila booking tidak terbentuk.
-- :'bk' TIDAK terinterpolasi psql di dalam tubuh DO $$ ... $$ (psql tidak
-- menginterpolasi variabel di dalam string literal/dollar-quote), jadi ID
-- dilewatkan lewat GUC sesi.
select set_config('sewaan.test_bk', :'bk', false);
do $$ begin
  if not exists (select 1 from public.bookings where id = current_setting('sewaan.test_bk', true)::uuid) then
    raise exception 'SEWAAN-TEST: INSERT booking memasukkan 0 baris (mitra/layanan tidak ketemu)';
  end if;
end $$;
select pg_sleep(5);
commit;
SQL
cat > "$TMP/b.sql" <<'SQL'
begin;
set session authorization authenticated;
select set_config('sewaan.test_uid', :'cust', false);
select set_config('request.jwt.claims', '{"role":"authenticated"}', false);
insert into public.bookings
  (id, customer_id, partner_id, partner_service_id, address_snapshot, scheduled_at,
   service_price, service_fee, total_price, commission_amount, partner_amount, payment_method)
select :'bk', :'cust', v.id, ps.id,
  'Jl. Tes', now() + interval '2 hours',
  :price, :fee, :total, :comm, :partner, 'cash'
-- Mitra dari VIEW (lihat catatan di sesi A): join ke tabel dasar akan
-- menghasilkan 0 baris untuk authenticated.
from public.partner_profiles_public v
join public.partner_services ps on ps.partner_id = v.id
where v.display_name = 'Mitra Uji Bersih'
  and ps.service_id = (select id from public.services where slug = 'bersih-rumah-uji');
select set_config('sewaan.test_bk', :'bk', false);
do $$ begin
  if not exists (select 1 from public.bookings where id = current_setting('sewaan.test_bk', true)::uuid) then
    raise exception 'SEWAAN-TEST: INSERT booking memasukkan 0 baris (mitra/layanan tidak ketemu)';
  end if;
end $$;
commit;
SQL
# Heredoc di atas dikutip (<<'SQL') agar blok DO $$ ... $$ TIDAK diekspansi
# bash menjadi PID; nilai disuntik lewat variabel psql (-v) di pemanggilan.
echo "== Uji utama: dua INSERT bersamaan -> dua kode berbeda, tanpa duplicate key =="
$PSQL -v cust="$CUST" -v bk="$BK1" -v price="$PRICE" -v fee="$FEE" -v total="$TOTAL" -v comm="$COMM" -v partner="$PARTNER" -f "$TMP/a.sql" > "$TMP/a.log" 2>&1 &
APID=$!
sleep 1
$PSQL -v cust="$CUST" -v bk="$BK2" -v price="$PRICE" -v fee="$FEE" -v total="$TOTAL" -v comm="$COMM" -v partner="$PARTNER" -f "$TMP/b.sql" > "$TMP/b.log" 2>&1
BRC=$?
wait "$APID"
ARC=$?
APID=""
if [ "$ARC" -ne 0 ]; then
  say "Sesi A gagal (exit $ARC): GAGAL (isi a.log:)"
  cat "$TMP/a.log"
  FAIL=1
fi
if [ "$BRC" -ne 0 ]; then
  say "Sesi B gagal (exit $BRC): GAGAL (isi b.log:)"
  cat "$TMP/b.log"
  FAIL=1
fi
if grep -qi 'duplicate key' "$TMP/a.log" "$TMP/b.log"; then
  say "Ada duplicate key di log sesi: GAGAL"
  grep -i 'duplicate key' "$TMP/a.log" "$TMP/b.log"
  FAIL=1
else
  say "Tidak ada duplicate key di log kedua sesi: LOLOS"
fi
CODE1="$($PSQL -t -A -c "select booking_code from public.bookings where id = '$BK1';" 2>/dev/null)"
CODE2="$($PSQL -t -A -c "select booking_code from public.bookings where id = '$BK2';" 2>/dev/null)"
if [ -n "$CODE1" ] && [ -n "$CODE2" ] && [ "$CODE1" != "$CODE2" ]; then
  say "Dua kode berbeda: $CODE1 vs $CODE2: LOLOS"
else
  say "Kode tidak berbeda/ada yang kosong: BK1='$CODE1', BK2='$CODE2': GAGAL"
  FAIL=1
fi
if [[ "$CODE1" =~ ^SWN-[0-9]{8}-[0-9]{4,}$ && "$CODE2" =~ ^SWN-[0-9]{8}-[0-9]{4,}$ ]]; then
  say "Kedua kode berpola SWN-YYYYMMDD-NNNN+: LOLOS"
else
  say "Format kode salah: BK1='$CODE1', BK2='$CODE2': GAGAL"
  FAIL=1
fi

if [ "$FAIL" = 0 ]; then
  echo "[concurrency-booking-code] SEMUA UJI CONCURRENCY BOOKING_CODE: LOLOS"
  exit 0
else
  echo "[concurrency-booking-code] ADA UJI CONCURRENCY BOOKING_CODE GAGAL"
  exit 1
fi
