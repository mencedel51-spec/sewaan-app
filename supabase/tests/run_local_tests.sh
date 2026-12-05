#!/usr/bin/env bash
# SEWAAN — Jalankan migrasi + seed + uji fungsional di PostgreSQL lokal.
# Prasyarat: PostgreSQL 16+ terinstal dan berjalan (lihat README).
#   DB: sewaan_test (dibuat ulang tiap jalan — DATA UJI HILANG, itu sengaja).
#   Berjalan sebagai user postgres (peer/trust lokal).
set -u
DB="sewaan_test"
APP_DIR="$(cd "$(dirname "$0")/../.." && pwd)"
PSQL="psql -v ON_ERROR_STOP=1 -q"
# Gerbang bersama (P2 — 5 Des 2026): logika gerbang hidup di gates.sh agar
# test_gate_proof.sh menguji gerbang AKTUAL yang sama, bukan salinan teks.
# shellcheck source=supabase/tests/gates.sh
source "$APP_DIR/supabase/tests/gates.sh"
# Manifest test_id eksak (D-H1, FASE 1 — 6 Des 2026): daftar lengkap
# test_id yang diharapkan per suite. Gerbang gate_exact_inventory
# membandingkan tabel hasil dengan manifest ini, bukan dengan lantai
# jumlah (lantai longgar ">= 98" sudah dihapus).
MANIFEST="$APP_DIR/supabase/tests/test_inventory.txt"
# 0008 HARUS dalam SATU transaksi (K15: flag internal transaction-scoped
# hanya hidup di dalam satu transaksi). psql -1 = --single-transaction.
PSQL_1TX="psql -1 -v ON_ERROR_STOP=1 -q"

echo "== 0. Pastikan role postgres ada (P3b) =="
# Harness didokumentasikan "Berjalan sebagai user postgres", tapi initdb
# pg-ensure.sh memakai -U nobody dan TIDAK membuat role postgres — suite
# gagal di UJI 0 bila role belum ada. Buat bila belum ada, lewat koneksi
# superuser nobody (server lokal, trust). Bila langkah ini gagal (mis.
# server belum jalan), lanjut — psql berikut akan gagal dengan jelas.
psql -h "${PGHOST:-127.0.0.1}" -p "${PGPORT:-5433}" -U nobody -d postgres \
  -v ON_ERROR_STOP=1 -q <<'SQL' \
  || echo "PERINGATAN langkah 0: role postgres tidak bisa dipastikan (lanjut sebagai PGUSER=${PGUSER:-postgres})"
DO $$ BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'postgres') THEN
    CREATE ROLE postgres SUPERUSER LOGIN;
    RAISE NOTICE 'role postgres dibuat';
  END IF;
END $$;
SQL

echo "== 1. Buat ulang database $DB =="
dropdb --if-exists "$DB" >/dev/null 2>&1
createdb "$DB" || { echo "GAGAL membuat database"; exit 1; }

echo "== 2. Stub auth + storage =="
$PSQL -d "$DB" -f "$APP_DIR/supabase/tests/setup_stubs.sql" || exit 1

echo "== 3. Migrasi 0001-0007 (autocommit per file, seperti semula) =="
for f in "$APP_DIR"/supabase/migrations/000[1-7]*.sql; do
  echo "-- $f"
  $PSQL -d "$DB" -f "$f" || { echo "GAGAL di $f"; exit 1; }
done

echo "== 3a. Migrasi 0008 DALAM SATU TRANSAKSI (psql -1, syarat K15) =="
$PSQL_1TX -d "$DB" -f "$APP_DIR/supabase/migrations/0008_security_remediation.sql" \
  || { echo "GAGAL di 0008_security_remediation.sql"; exit 1; }

echo "== 3b. Canary anti-masking C-H1: harness TIDAK memberi grant service_role =="
# (C-H1, Fase 1 — 6 Des 2026): langkah ini SENGAJA TIDAK memberi GRANT
# tabel/sequence/storage apa pun ke service_role. Satu-satunya hak
# service_role atas tabel public HARUS berasal dari migrasi itu sendiri
# (0008 §16). Alasan tiap baris lama dihapus ada di
# /tmp/phase1/c-h1-step3b.md §1 (salinan kerja; isi diringkas di bawah).
#   (a) Tabel hasil harness (_uji_*): TIDAK BUTUH grant di sini —
#       keempat file uji memberi grant atas tabel hasilnya SENDIRI:
#       test_functional.sql:21, test_rls.sql:19,
#       test_security_0008.sql:32, test_rpc_verify_proof.sql:40
#       (masing-masing `grant select, insert, update, delete on
#       public._uji_* to anon, authenticated, service_role`).
#       Seed (langkah 4) + verifikasi struktur (langkah 5) + skrip
#       concurrency/gate/idempotensi berjalan sebagai postgres
#       (superuser), bukan service_role.
#   (b) storage.objects / storage.buckets: TIDAK BUTUH grant di sini —
#       setup_stubs.sql sudah memberinya ke service_role (meniru
#       default Supabase). §16 memang TIDAK memberi grant storage
#       karena tidak dibutuhkan: verify_payment_proof adalah SECURITY
#       DEFINER (membaca storage.objects sebagai owner postgres) dan
#       tidak ada handler yang query skema storage via PostgREST.
#   (c) Canary di bawah MEMBUKTIKAN harness tidak menutupi kekurangan
#       0008: bila service_role ternyata masih memegang hak atas tabel
#       yang TIDAK ADA di §16 (categories SELECT / payments DELETE),
#       suite BERHENTI di sini dengan pesan jelas — bukan lolos palsu.
$PSQL -d "$DB" <<'SQL' || exit 1
do $$
begin
  if has_table_privilege('service_role', 'public.categories', 'SELECT') then
    raise exception 'MASKING C-H1: service_role masih punya SELECT atas public.categories — ada grant blanket di luar 0008 §16 (periksa langkah 3b / migrasi). Suite dihentikan.';
  end if;
  if has_table_privilege('service_role', 'public.payments', 'DELETE') then
    raise exception 'MASKING C-H1: service_role masih punya DELETE atas public.payments — ada grant blanket di luar 0008 §16 (periksa langkah 3b / migrasi). Suite dihentikan.';
  end if;
  raise notice '3b canary: service_role bersih dari grant blanket (categories SELECT=false, payments DELETE=false)';
end $$;
SQL

echo "== 4. Seed =="
$PSQL -d "$DB" -f "$APP_DIR/supabase/seed.sql" || exit 1

echo "== 5. Verifikasi struktur =="
$PSQL -d "$DB" <<'SQL'
select 'tabel public: ' || count(*) from pg_tables where schemaname = 'public';
select 'tabel RLS aktif: ' || count(*) from pg_class c
  join pg_namespace n on n.oid = c.relnamespace
 where n.nspname = 'public' and c.relkind = 'r' and c.relrowsecurity;
select 'policy RLS: ' || count(*) from pg_policies where schemaname = 'public';
select 'bucket storage: ' || count(*) from storage.buckets;
select 'kategori (induk): ' || count(*) from categories where parent_id is null;
select 'kategori (total): ' || count(*) from categories;
select 'platform_settings: ' || count(*) from platform_settings;
select 'function transition_booking ada: ' || exists(
  select 1 from pg_proc where proname = 'transition_booking');
select 'function generate_booking_code ada: ' || exists(
  select 1 from pg_proc where proname = 'generate_booking_code');
select 'migrasi 0008 diterapkan (index proof unik ada): ' || exists(
  select 1 from pg_indexes where indexname = 'payments_proof_path_unique');
select 'view partner_profiles_public ada: ' || exists(
  select 1 from pg_views where viewname = 'partner_profiles_public');
SQL

echo "== 6. Uji fungsional =="
$PSQL -d "$DB" -f "$APP_DIR/supabase/tests/test_functional.sql" || exit 1

echo "== 6b. Gerbang: tidak boleh ada uji fungsional GAGAL (G) + inventaris eksak (D-H1) =="
gate_no_failures "$DB" public._uji_functional_results \
  || { echo "GAGAL: ada uji fungsional yang GAGAL (select * from public._uji_functional_results where hasil = 'GAGAL')"; exit 1; }
gate_exact_inventory "$DB" public._uji_functional_results functional "$MANIFEST" \
  || { echo "GAGAL: tabel hasil fungsional tidak cocok dengan manifest test_inventory.txt (suite functional)"; exit 1; }

echo "== 6c. Uji E-H1 (setting require_paid_before_completed) =="
# Dijalankan segera setelah fungsional: memakai fixture test_functional.sql
# (users 1111/2222, service 'bersih-rumah-uji'). Setting dikembalikan ke
# 'false' di akhir file uji.
$PSQL -d "$DB" -f "$APP_DIR/supabase/tests/test_eh1.sql" || exit 1

echo "== 6d. Gerbang E-H1: tidak boleh ada GAGAL + inventaris eksak (D-H1) =="
gate_no_failures "$DB" public._uji_eh1_results \
  || { echo "GAGAL: ada uji E-H1 yang GAGAL (select * from public._uji_eh1_results where hasil = 'GAGAL')"; exit 1; }
gate_exact_inventory "$DB" public._uji_eh1_results eh1 "$MANIFEST" \
  || { echo "GAGAL: tabel hasil E-H1 tidak cocok dengan manifest test_inventory.txt (suite eh1)"; exit 1; }

echo "== 7. Uji RLS =="
$PSQL -d "$DB" -f "$APP_DIR/supabase/tests/test_rls.sql" || exit 1

echo "== 7b. Gerbang: tidak boleh ada uji RLS GAGAL (G) + inventaris eksak (D-H1) =="
gate_no_failures "$DB" public._uji_rls_results \
  || { echo "GAGAL: ada uji RLS yang GAGAL (select * from public._uji_rls_results where hasil = 'GAGAL')"; exit 1; }
gate_exact_inventory "$DB" public._uji_rls_results rls "$MANIFEST" \
  || { echo "GAGAL: tabel hasil RLS tidak cocok dengan manifest test_inventory.txt (suite rls)"; exit 1; }

echo "== 8. Uji keamanan 0008 =="
$PSQL -d "$DB" -f "$APP_DIR/supabase/tests/test_security_0008.sql" || exit 1

echo "== 8b. Gerbang: tidak boleh ada uji keamanan GAGAL + inventaris eksak (D-H1) =="
# D-H1 (FASE 1): lantai lama ">= 98" DIHAPUS — lantai longgar menyembunyikan
# penghapusan tes diam-diam (hingga 23 tes bisa hilang dan suite tetap
# hijau). Gerbang inventaris membandingkan 155 test_id keamanan dengan
# manifest test_inventory.txt secara eksak (hilang/ekstra/GAGAL -> tolak).
gate_no_failures "$DB" public._uji_security_results \
  || { echo "GAGAL: ada uji keamanan 0008 yang GAGAL (lihat ringkasan di atas)"; exit 1; }
gate_exact_inventory "$DB" public._uji_security_results security "$MANIFEST" \
  || { echo "GAGAL: tabel hasil keamanan tidak cocok dengan manifest test_inventory.txt (suite security)"; exit 1; }

echo "== 9. Uji concurrency proof path (dua transaksi, path sama) =="
bash "$APP_DIR/supabase/tests/test_concurrency_proof_path.sh" "$DB" \
  || { echo "GAGAL uji concurrency"; exit 1; }

echo "== 9b. Uji concurrency booking_code (dua INSERT bersamaan, P1) =="
bash "$APP_DIR/supabase/tests/test_concurrency_booking_code.sh" "$DB" \
  || { echo "GAGAL uji concurrency booking_code"; exit 1; }

echo "== 9c. Uji RPC verify_payment_proof (P0) =="
$PSQL -d "$DB" -f "$APP_DIR/supabase/tests/test_rpc_verify_proof.sql" || exit 1

echo "== 9d. Gerbang: tidak boleh ada uji RPC GAGAL + inventaris eksak (D-H1) =="
gate_no_failures "$DB" public._uji_rpc_results \
  || { echo "GAGAL: ada uji RPC yang GAGAL (select * from public._uji_rpc_results where hasil = 'GAGAL')"; exit 1; }
gate_exact_inventory "$DB" public._uji_rpc_results rpc "$MANIFEST" \
  || { echo "GAGAL: tabel hasil RPC tidak cocok dengan manifest test_inventory.txt (suite rpc)"; exit 1; }

echo "== 9e. Uji RPC confirm_manual_payment (A-H1) =="
$PSQL -d "$DB" -f "$APP_DIR/supabase/tests/test_rpc_confirm.sql" || exit 1

echo "== 9f. Gerbang: tidak boleh ada uji confirm GAGAL + inventaris eksak (D-H1) =="
gate_no_failures "$DB" public._uji_cfm_results \
  || { echo "GAGAL: ada uji confirm yang GAGAL (select * from public._uji_cfm_results where hasil = 'GAGAL')"; exit 1; }
gate_exact_inventory "$DB" public._uji_cfm_results cfm "$MANIFEST" \
  || { echo "GAGAL: tabel hasil confirm tidak cocok dengan manifest test_inventory.txt (suite cfm)"; exit 1; }

echo "== 10. Bukti gerbang (test_gate_proof.sh atas gerbang AKTUAL gates.sh) =="
bash "$APP_DIR/supabase/tests/test_gate_proof.sh" \
  || { echo "GAGAL bukti gerbang"; exit 1; }

echo "== 11. Uji idempotensi 0008 (penerapan penuh 2x) =="
bash "$APP_DIR/supabase/tests/test_idempotency_0008.sh" \
  || { echo "GAGAL uji idempotensi"; exit 1; }

echo "== SELESAI =="
