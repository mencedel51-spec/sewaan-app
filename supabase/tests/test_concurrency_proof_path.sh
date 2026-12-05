#!/usr/bin/env bash
# SEWAAN — Uji concurrency K12 (unique index payments_proof_path_unique).
# Skenario: dua transaksi bersamaan melampirkan path bukti YANG SAMA ke dua
# payment berbeda pada SATU booking (path memuat booking_id, jadi hanya
# payment se-booking yang bisa berbagi path secara format-valid).
#   - Transaksi A: UPDATE P1 -> path X (belum COMMIT) + pg_sleep.
#   - Transaksi B (0,5 dtk kemudian): UPDATE P2 -> path X. Guard P2 lolos
#     (baris A belum terlihat di READ COMMITTED), lalu B HARUS terblokir
#     di unique index dan GAGAL duplicate key setelah A COMMIT.
#   - Kontrol negatif: tanpa index, guard saja TIDAK cukup — keduanya
#     berhasil (membuktikan index adalah penegaknya, bukan guard).
# Argumen: $1 = nama DB (default sewaan_test). Memakai psql dari PATH dan
# env PGHOST/PGPORT/PGUSER yang sama dengan run_local_tests.sh.
# Keluar 0 bila lolos, 1 bila gagal. TIDAK mengubah file repo apa pun.
#
# TOCTOU BUKTI TRANSFER (diperbarui P2 — 5 Des 2026; baca bersama komentar
# UJI 7 di test_functional.sql): skrip ini membuktikan SATU lapis
# pertahanan — guard attach-time saja TIDAK cukup (kontrol negatif: tanpa
# unique index K12, dua transaksi bersamaan berhasil memakai path sama),
# dan index K12 menutup race attach-bersamaan. Yang TIDAK dibuktikan
# skrip ini:
#   * Jendela attach -> confirm: file bisa dihapus/ditimpa (re-upload
#     konten berbeda ke path sama) setelah attach dan sebelum admin
#     mengonfirmasi; skrip ini tidak menguji jendela itu.
#   * Lapis confirm-time kini ADA (confirm-manual-payment memverifikasi
#     ulang bukti sebelum UPDATE; P0 memindahkannya ke RPC
#     verify_payment_proof) — tetapi jendela RESIDUAL tetap ada: antara
#     verifikasi dan UPDATE tidak ada lock/hash konten, jadi file masih
#     bisa diganti setelah lolos verifikasi. Lapis ini MEMPERSEMPIT,
#     BUKAN menutup penuh, jendela TOCTOU.
#   * Penghapusan file setelah confirm tidak terdeteksi (tidak ada
#     pemeriksaan pasca-confirm).
# CATATAN SUPERUSER (P2 — 5 Des 2026): skrip ini berjalan sebagai superuser
# postgres (role yang dipakai run_local_tests.sh), BUKAN sebagai
# authenticated/anon lewat PostgREST. Yang terbukti di sini adalah GUARD
# (trigger) + INDEX — bukan jalur POLICY RLS (policy tidak dievaluasi
# untuk superuser/BYPASSRLS). Bukti jalur policy ada di S9/S-D3-storage
# (test_security_0008.sql, SET SESSION AUTHORIZATION).
set -u
DB="${1:-sewaan_test}"
PSQL="psql -v ON_ERROR_STOP=1 -q -d $DB"
TMP="$(mktemp -d)"
# (P2 — 5 Des 2026) Pemulihan index anti-abort: kontrol negatif MENJATUHKAN
# index payments_proof_path_unique lalu membuatnya ulang di akhir. Bila
# skrip gagal/terbunuh di antara keduanya, index hilang dan DB uji rusak
# untuk suite berikutnya. Trap EXIT ini mengembalikan index secara
# idempotent (IF NOT EXISTS) pada SETIAP jalan keluar — sukses, gagal,
# maupun terbunuh — dan MELAPORKAN secara eksplisit bila pemulihan gagal
# (bukan diam-diam). Pemulihan fixture payment (proof NULL) sengaja TIDAK
# dilakukan trap: keadaan fixture yang kotor terlihat dari uji berikutnya,
# bukan disembunyikan.
restore_index() {
  if ! $PSQL -t -A -c "select 1 from pg_indexes where indexname = 'payments_proof_path_unique';" 2>/dev/null | grep -q '^1$'; then
    echo "[concurrency] PERINGATAN trap: index payments_proof_path_unique hilang, memulihkan..."
    $PSQL -c "create unique index if not exists payments_proof_path_unique on public.payments (proof_storage_path) where proof_storage_path is not null;" \
      || echo "[concurrency] GAGAL MEMULIHKAN index payments_proof_path_unique — pulihkan manual sebelum suite berikutnya"
  fi
}
trap 'restore_index; rm -rf "$TMP"' EXIT

CUST='44444444-4444-4444-4444-444444444444'
BK='cccccccc-cccc-cccc-cccc-cccccccccc01'
P1='dddddddd-dddd-dddd-dddd-dddddddddd01'
P2='dddddddd-dddd-dddd-dddd-dddddddddd02'
PATH_JPG="$CUST/$BK.jpg"
PATH_PNG="$CUST/$BK.png"
FAIL=0
say() { echo "[concurrency] $*"; }

echo "== Setup fixture concurrency =="
$PSQL <<SQL || { echo "GAGAL setup fixture"; exit 1; }
insert into auth.users (id, email) values
  ('$CUST', 'pelanggan2@contoh.id') on conflict (id) do nothing;
insert into public.bookings
  (id, customer_id, partner_id, partner_service_id, address_snapshot, scheduled_at,
   service_price, service_fee, total_price, commission_amount, partner_amount, payment_method)
select '$BK', '$CUST', pp.id, ps.id,
  'Jl. Contoh No. 1, Neglasari, Tangerang', now() + interval '2 hours',
  100000, 0, 100000, 0, 100000, 'cash'
from public.partner_profiles pp
join public.partner_services ps on ps.partner_id = pp.id
where pp.user_id = '22222222-2222-2222-2222-222222222222'
  and ps.service_id = (select id from public.services where slug = 'bersih-rumah-uji')
on conflict (id) do nothing;
insert into public.payments
  (id, booking_id, method, status, amount, gateway, idempotency_key)
values
  ('$P1', '$BK', 'bank_transfer', 'unpaid', 100000, 'manual', 'sec-cc-1'),
  ('$P2', '$BK', 'bank_transfer', 'unpaid', 100000, 'manual', 'sec-cc-2')
on conflict (id) do nothing;
insert into storage.objects (bucket_id, name, owner, owner_id) values
  ('payment_proofs', '$PATH_JPG', '$CUST', '$CUST'),
  ('payment_proofs', '$PATH_PNG', '$CUST', '$CUST')
on conflict do nothing;
update public.payments set proof_storage_path = null
 where id in ('$P1', '$P2');
SQL

run_pair() {
  # $1 = path, $2 = label (untuk log)
  local path="$1" label="$2"
  cat > "$TMP/a.sql" <<SQL
begin;
select set_config('sewaan.test_uid', '$CUST', false);
select set_config('request.jwt.claims', '{"role":"authenticated"}', false);
update public.payments set proof_storage_path = '$path' where id = '$P1';
select pg_sleep(5);
commit;
SQL
  cat > "$TMP/b.sql" <<SQL
begin;
select set_config('sewaan.test_uid', '$CUST', false);
select set_config('request.jwt.claims', '{"role":"authenticated"}', false);
update public.payments set proof_storage_path = '$path' where id = '$P2';
commit;
SQL
  $PSQL -f "$TMP/a.sql" > "$TMP/a-$label.log" 2>&1 &
  local apid=$!
  sleep 1
  $PSQL -f "$TMP/b.sql" > "$TMP/b-$label.log" 2>&1
  local brc=$?
  wait $apid
  local arc=$?
  echo "$brc $arc"
}

echo "== Uji utama: B harus gagal duplicate key (index aktif) =="
run_pair "$PATH_JPG" main
if grep -q 'duplicate key value violates unique constraint "payments_proof_path_unique"' "$TMP/b-main.log"; then
  say "B gagal duplicate key pada index: LOLOS"
else
  say "B TIDAK gagal duplicate key: GAGAL (isi b-main.log:)"
  cat "$TMP/b-main.log"
  FAIL=1
fi
PROOF1="$($PSQL -t -A -c "select proof_storage_path from public.payments where id = '$P1';")"
PROOF2="$($PSQL -t -A -c "select proof_storage_path from public.payments where id = '$P2';")"
if [ "$PROOF1" = "$PATH_JPG" ] && [ -z "$PROOF2" ]; then
  say "Keadaan akhir: P1=$PATH_JPG, P2=NULL: LOLOS"
else
  say "Keadaan akhir salah: P1='$PROOF1', P2='$PROOF2': GAGAL"
  FAIL=1
fi

echo "== Kontrol negatif: tanpa index, guard saja TIDAK cukup =="
$PSQL -c "drop index if exists payments_proof_path_unique;" || { echo "GAGAL drop index"; exit 1; }
$PSQL -c "update public.payments set proof_storage_path = null where id in ('$P1', '$P2');" >/dev/null
run_pair "$PATH_PNG" control
if grep -q 'duplicate key' "$TMP/b-control.log"; then
  say "Kontrol: B gagal TANPA index (tak terduga): GAGAL"
  FAIL=1
else
  say "Kontrol: B tidak gagal tanpa index (sesuai harapan): LOLOS"
fi
CPROOF1="$($PSQL -t -A -c "select proof_storage_path from public.payments where id = '$P1';")"
CPROOF2="$($PSQL -t -A -c "select proof_storage_path from public.payments where id = '$P2';")"
if [ "$CPROOF1" = "$PATH_PNG" ] && [ "$CPROOF2" = "$PATH_PNG" ]; then
  say "Kontrol: kedua payment berhasil memakai path sama tanpa index (guard saja tidak cukup): LOLOS"
else
  say "Kontrol: keadaan akhir salah: P1='$CPROOF1', P2='$CPROOF2': GAGAL"
  FAIL=1
fi

echo "== Pulihkan index + bersihkan fixture =="
$PSQL <<SQL || { echo "GAGAL pulihkan index"; exit 1; }
select set_config('sewaan.test_uid', '$CUST', false);
select set_config('request.jwt.claims', '{"role":"authenticated"}', false);
update public.payments set proof_storage_path = null where id = '$P2';
SQL
$PSQL -c "create unique index payments_proof_path_unique on public.payments (proof_storage_path) where proof_storage_path is not null;" \
  || { echo "GAGAL membuat ulang index"; exit 1; }
if $PSQL -t -A -c "select count(*) from pg_indexes where indexname = 'payments_proof_path_unique';" | grep -q '^1$'; then
  say "Index payments_proof_path_unique dipulihkan: LOLOS"
else
  say "Index tidak kembali: GAGAL"
  FAIL=1
fi

if [ "$FAIL" = 0 ]; then
  echo "[concurrency] SEMUA UJI CONCURRENCY: LOLOS"
  exit 0
else
  echo "[concurrency] ADA UJI CONCURRENCY GAGAL"
  exit 1
fi
