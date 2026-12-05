#!/usr/bin/env bash
# SEWAAN — Bukti gerbang G bekerja (P2 — 5 Des 2026, ditulis ulang).
# Membuktikan, TANPA menyentuh file uji asli, bahwa gerbang benar-benar
# menggagalkan suite bila ada GAGAL — dan bahwa gerbang TIDAK lolos
# vacuous bila tabel hasil kosong:
#   1. Satu baris GAGAL di tabel hasil -> gate_no_failures HARUS gagal.
#   2. Tanpa GAGAL (hanya LOLOS) -> gate_no_failures HARUS lolos.
#   3. Tabel hasil KOSONG -> gate_nonempty HARUS gagal (lolos vacuous
#      tertutup); tabel berisi -> lolos; exact yang tidak cocok -> gagal.
#   4. Gerbang akhir file uji (DO ... RAISE EXCEPTION) HARUS membuat psql
#      keluar nonzero saat ada GAGAL, dan lolos saat semua LOLOS.
#   5. (D-H1, FASE 1) Gerbang inventaris gate_exact_inventory HARUS:
#      lolos bila tabel hasil sama persis dengan manifest (semua LOLOS);
#      gagal bila satu test_id hilang, satu ID ekstra, satu GAGAL, tabel
#      kosong, atau manifest mengandung duplikat.
# PENDEKATAN (perbaikan kelemahan lama): skrip ini TIDAK LAGI menyalin teks
# query gerbang. Ia men-source supabase/tests/gates.sh — file yang SAMA
# dipakai run_local_tests.sh — dan memanggil fungsi gerbangnya langsung.
# Gerbang akhir file uji diuji dengan MENGEKSEKUSI TEKS ASLI yang dibaca
# dari file uji saat runtime (ekor file mulai marker
# '-- Ringkasan + GERBANG (G)'), sehingga perubahan gerbang di file uji
# otomatis ikut teruji. Skrip juga memverifikasi bahwa runner benar-benar
# men-source gates.sh (bila tidak, bukti ini tidak berlaku).
# Memakai DB sendiri (sewaan_gate_test) agar tidak mengganggu sewaan_test.
# Keluar 0 bila semua pembuktian sesuai harapan, 1 bila tidak.
# Prasyarat: server lokal jalan (~/workspace/pg-ensure.sh), PGUSER=postgres.
set -u
APP_DIR="$(cd "$(dirname "$0")/../.." && pwd)"
# shellcheck source=supabase/tests/gates.sh
source "$APP_DIR/supabase/tests/gates.sh"
DB="sewaan_gate_test"
PSQL="psql -v ON_ERROR_STOP=1 -q -d $DB"
FAIL=0
say() { echo "[gate-proof] $*"; }

echo "== Bukti 0: runner memakai gates.sh yang sama (bukan salinan) =="
if grep -q 'supabase/tests/gates.sh' "$APP_DIR/supabase/tests/run_local_tests.sh"; then
  say "Bukti 0 runner men-source gates.sh: TERBUKTI"
else
  say "Bukti 0 runner TIDAK men-source gates.sh — bukti gerbang TIDAK BERLAKU"; FAIL=1
fi


dropdb --if-exists "$DB" >/dev/null 2>&1
createdb "$DB" || { say "GAGAL membuat database"; exit 1; }
$PSQL <<'SQL'
create table public._uji_functional_results (test_id text primary key, hasil text not null check (hasil in ('LOLOS','GAGAL')), detail text);
create table public._uji_rls_results (test_id text primary key, hasil text not null check (hasil in ('LOLOS','GAGAL')), detail text);
SQL

# Gerbang akhir file uji: eksekusi TEKS ASLI dari file uji (bukan salinan).
gate_do_functional() {
  sed -n '/-- Ringkasan + GERBANG (G)/,$p' "$APP_DIR/supabase/tests/test_functional.sql" | $PSQL -q
}
gate_do_rls() {
  sed -n '/-- Ringkasan + GERBANG (G)/,$p' "$APP_DIR/supabase/tests/test_rls.sql" | $PSQL -q
}

echo "== Bukti 1: satu GAGAL sengaja -> gerbang HARUS gagal =="
$PSQL -c "insert into public._uji_functional_results values ('PROOF-1', 'GAGAL', 'gagal sengaja untuk bukti gerbang'), ('PROOF-OK', 'LOLOS', 'ok');" >/dev/null
$PSQL -c "insert into public._uji_rls_results values ('PROOF-1', 'GAGAL', 'gagal sengaja untuk bukti gerbang');" >/dev/null
if gate_no_failures "$DB" public._uji_functional_results >/dev/null; then say "Bukti 1a gate_no_failures fungsional: LOLOS padahal ada GAGAL — GERBANG RUSAK"; FAIL=1;
else say "Bukti 1a gate_no_failures fungsional menolak suite berisi GAGAL: TERBUKTI (exit nonzero)"; fi
if gate_no_failures "$DB" public._uji_rls_results >/dev/null; then say "Bukti 1b gate_no_failures RLS: LOLOS padahal ada GAGAL — GERBANG RUSAK"; FAIL=1;
else say "Bukti 1b gate_no_failures RLS menolak suite berisi GAGAL: TERBUKTI (exit nonzero)"; fi
if gate_do_functional >/dev/null 2>&1; then say "Bukti 1c DO-raise fungsional (teks asli): tidak raise padahal ada GAGAL — GERBANG RUSAK"; FAIL=1;
else say "Bukti 1c DO-raise fungsional (teks asli) membuat psql exit nonzero saat ada GAGAL: TERBUKTI"; fi
if gate_do_rls >/dev/null 2>&1; then say "Bukti 1d DO-raise RLS (teks asli): tidak raise padahal ada GAGAL — GERBANG RUSAK"; FAIL=1;
else say "Bukti 1d DO-raise RLS (teks asli) membuat psql exit nonzero saat ada GAGAL: TERBUKTI"; fi

echo "== Bukti 2: tanpa GAGAL (hanya LOLOS) -> gerbang HARUS lolos =="
$PSQL -c "delete from public._uji_functional_results where hasil = 'GAGAL'; delete from public._uji_rls_results where hasil = 'GAGAL';" >/dev/null
if gate_no_failures "$DB" public._uji_functional_results >/dev/null; then say "Bukti 2a gate_no_failures fungsional lolos saat semua LOLOS: TERBUKTI";
else say "Bukti 2a gate_no_failures fungsional menolak suite semua-LOLOS — GERBANG RUSAK"; FAIL=1; fi
if gate_no_failures "$DB" public._uji_rls_results >/dev/null; then say "Bukti 2b gate_no_failures RLS lolos saat semua LOLOS: TERBUKTI";
else say "Bukti 2b gate_no_failures RLS menolak suite semua-LOLOS — GERBANG RUSAK"; FAIL=1; fi
if gate_do_functional >/dev/null 2>&1; then say "Bukti 2c DO-raise fungsional (teks asli) lolos saat semua LOLOS: TERBUKTI";
else say "Bukti 2c DO-raise fungsional raise padahal semua LOLOS — GERBANG RUSAK"; FAIL=1; fi
if gate_do_rls >/dev/null 2>&1; then say "Bukti 2d DO-raise RLS (teks asli) lolos saat semua LOLOS: TERBUKTI";
else say "Bukti 2d DO-raise RLS raise padahal semua LOLOS — GERBANG RUSAK"; FAIL=1; fi

echo "== Bukti 3: tabel kosong -> gate_nonempty HARUS gagal (anti-vacuous) =="
$PSQL -c "delete from public._uji_functional_results; delete from public._uji_rls_results;" >/dev/null
if gate_nonempty "$DB" public._uji_functional_results 1 >/dev/null; then say "Bukti 3a gate_nonempty: LOLOS padahal tabel KOSONG — CELAH VACUOUS"; FAIL=1;
else say "Bukti 3a gate_nonempty menolak tabel kosong: TERBUKTI"; fi
$PSQL -c "insert into public._uji_functional_results values ('PROOF-OK', 'LOLOS', 'ok');" >/dev/null
if gate_nonempty "$DB" public._uji_functional_results 1 >/dev/null; then say "Bukti 3b gate_nonempty lolos saat 1 baris (>= 1): TERBUKTI";
else say "Bukti 3b gate_nonempty menolak tabel berisi 1 baris — GERBANG RUSAK"; FAIL=1; fi
if gate_nonempty "$DB" public._uji_functional_results 1 exact >/dev/null; then say "Bukti 3c gate_nonempty exact lolos saat 1 baris (tepat 1): TERBUKTI";
else say "Bukti 3c gate_nonempty exact menolak 1 baris padahal tepat 1 — GERBANG RUSAK"; FAIL=1; fi
if gate_nonempty "$DB" public._uji_functional_results 2 exact >/dev/null; then say "Bukti 3d gate_nonempty exact: LOLOS padahal 1 != 2 — GERBANG RUSAK"; FAIL=1;
else say "Bukti 3d gate_nonempty exact menolak 1 baris saat harap tepat 2: TERBUKTI"; fi

echo "== Bukti 4: gerbang inventaris gate_exact_inventory (D-H1) =="
INV_MANIFEST="$(mktemp)"
printf 'demo DEMO-1\ndemo DEMO-2\n' > "$INV_MANIFEST"
$PSQL -c "create table public._uji_inv_results (test_id text primary key, hasil text not null check (hasil in ('LOLOS','GAGAL')), detail text);" >/dev/null
$PSQL -c "insert into public._uji_inv_results values ('DEMO-1', 'LOLOS', 'ok'), ('DEMO-2', 'LOLOS', 'ok');" >/dev/null
if gate_exact_inventory "$DB" public._uji_inv_results demo "$INV_MANIFEST" >/dev/null; then say "Bukti 4a inventaris lolos saat tabel sama persis dengan manifest: TERBUKTI";
else say "Bukti 4a inventaris menolak tabel yang sama persis dengan manifest — GERBANG RUSAK"; FAIL=1; fi
$PSQL -c "delete from public._uji_inv_results where test_id = 'DEMO-2';" >/dev/null
if gate_exact_inventory "$DB" public._uji_inv_results demo "$INV_MANIFEST" >/dev/null; then say "Bukti 4b inventaris: LOLOS padahal satu test_id HILANG — CELAH D-H1"; FAIL=1;
else say "Bukti 4b inventaris menolak saat satu test_id hilang: TERBUKTI"; fi
$PSQL -c "insert into public._uji_inv_results values ('DEMO-2', 'LOLOS', 'ok'), ('DEMO-3', 'LOLOS', 'ekstra');" >/dev/null
if gate_exact_inventory "$DB" public._uji_inv_results demo "$INV_MANIFEST" >/dev/null; then say "Bukti 4c inventaris: LOLOS padahal ada test_id EKSTRA — CELAH D-H1"; FAIL=1;
else say "Bukti 4c inventaris menolak saat ada test_id ekstra (belum di manifest): TERBUKTI"; fi
$PSQL -c "delete from public._uji_inv_results where test_id = 'DEMO-3'; update public._uji_inv_results set hasil = 'GAGAL' where test_id = 'DEMO-2';" >/dev/null
if gate_exact_inventory "$DB" public._uji_inv_results demo "$INV_MANIFEST" >/dev/null; then say "Bukti 4d inventaris: LOLOS padahal ada GAGAL — GERBANG RUSAK"; FAIL=1;
else say "Bukti 4d inventaris menolak saat satu baris GAGAL: TERBUKTI"; fi
$PSQL -c "delete from public._uji_inv_results;" >/dev/null
if gate_exact_inventory "$DB" public._uji_inv_results demo "$INV_MANIFEST" >/dev/null; then say "Bukti 4e inventaris: LOLOS padahal tabel KOSONG — CELAH VACUOUS"; FAIL=1;
else say "Bukti 4e inventaris menolak tabel kosong: TERBUKTI"; fi
$PSQL -c "insert into public._uji_inv_results values ('DEMO-1', 'LOLOS', 'ok'), ('DEMO-2', 'LOLOS', 'ok');" >/dev/null
printf 'demo DEMO-1\ndemo DEMO-1\ndemo DEMO-2\n' > "$INV_MANIFEST"
if gate_exact_inventory "$DB" public._uji_inv_results demo "$INV_MANIFEST" >/dev/null; then say "Bukti 4f inventaris: LOLOS padahal manifest mengandung DUPLIKAT — GERBANG RUSAK"; FAIL=1;
else say "Bukti 4f inventaris menolak manifest dengan test_id duplikat: TERBUKTI"; fi
rm -f "$INV_MANIFEST"

dropdb --if-exists "$DB" >/dev/null 2>&1
if [ "$FAIL" = 0 ]; then echo "[gate-proof] SEMUA BUKTI GERBANG: TERBUKTI"; exit 0;
else echo "[gate-proof] ADA BUKTI GERBANG GAGAL"; exit 1; fi
