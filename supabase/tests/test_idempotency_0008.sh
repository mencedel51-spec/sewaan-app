#!/usr/bin/env bash
# SEWAAN — Uji idempotensi migrasi 0008 (H, P2 — 5 Des 2026, direvisi).
# Menerapkan 0008 DUA KALI terhadap DB uji dan mencatat hasilnya.
#   Fase A (0008 hasil revisi, dua kali): DIHARAPKAN LOLOS keduanya —
#     4 perbaikan idempotensi kini SUDAH diterapkan ke 0008 itu sendiri
#     (index IF NOT EXISTS; DROP TRIGGER IF EXISTS sebelum kedua trigger
#     baru; CREATE OR REPLACE VIEW). Sebelum perbaikan, penerapan ke-2
#     GAGAL 'relation already exists' (hipotesis audit lama).
#   Fase B (salinan patched di /tmp): salinan dengan sed yang sama,
#     dua kali -> DIHARAPKAN LOLOS keduanya (redundan dengan Fase A,
#     dipertahankan sebagai kontrol bahwa perbaikan sed tetap konsisten).
# Skrip ini BERDIRI SENDIRI — TIDAK mengubah alur suite utama
# (run_local_tests.sh) dan TIDAK mengubah 0008.
# Keluar 0 bila keempat penerapan LOLOS; keluar 1 bila ada yang GAGAL.
# Prasyarat: server lokal jalan (~/workspace/pg-ensure.sh), PGUSER=postgres.
#
# KETERBATASAN (P2 — 5 Des 2026, JANGAN klaim lebih dari ini): yang diuji
# HANYA penerapan ulang PENUH pada DB yang sudah berisi 0008 (skenario
# 'db push dijalankan 2x'). TIDAK diuji: penerapan ulang setelah GAGAL DI
# TENGAH file (partial state — satu-satunya skenario berbahaya yang
# tersisa, lihat audit §11; butuh harness yang sengaja menggagalkan
# migrasi di tengah jalan lalu menerapkan ulang), dan penerapan ulang
# dengan data produksi yang berubah. Sub-poin itu tetap PARTIAL/
# UNRESOLVED. Penerapan 0008 di run_local_tests.sh memakai SATU transaksi
# (psql -1, syarat K15), sehingga gagal-tengah di konteks itu me-rollback
# seluruh file — tetapi itu BUKAN bukti re-apply pasca-gagal-tengah.
set -u
APP_DIR="$(cd "$(dirname "$0")/../.." && pwd)"
DB="sewaan_idem_test"
PSQL="psql -v ON_ERROR_STOP=1 -q -d $DB"
PSQL_1TX="psql -1 -v ON_ERROR_STOP=1 -q -d $DB"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
FAIL=0
say() { echo "[idempotency] $*"; }

setup_db() {
  dropdb --if-exists "$DB" >/dev/null 2>&1
  createdb "$DB" || { say "GAGAL membuat database"; exit 1; }
  $PSQL -f "$APP_DIR/supabase/tests/setup_stubs.sql" >/dev/null || { say "GAGAL stub"; exit 1; }
  for f in "$APP_DIR"/supabase/migrations/000[1-7]*.sql; do
    $PSQL -f "$f" >/dev/null || { say "GAGAL di $f"; exit 1; }
  done
  $PSQL -f "$APP_DIR/supabase/seed.sql" >/dev/null || { say "GAGAL seed"; exit 1; }
}

echo "== Fase A: 0008 hasil revisi, diterapkan 2x (diharapkan: LOLOS, LOLOS) =="
setup_db
if $PSQL_1TX -f "$APP_DIR/supabase/migrations/0008_security_remediation.sql" >"$TMP/a1.log" 2>&1; then
  say "A1 penerapan pertama 0008: LOLOS"
else
  say "A1 penerapan pertama 0008: GAGAL (tak terduga — lihat $TMP/a1.log)"; cat "$TMP/a1.log"; FAIL=1
fi
if $PSQL_1TX -f "$APP_DIR/supabase/migrations/0008_security_remediation.sql" >"$TMP/a2.log" 2>&1; then
  say "A2 penerapan kedua 0008: LOLOS (perbaikan idempotensi bekerja)"
else
  say "A2 penerapan kedua 0008: GAGAL (0008 TIDAK idempotent)"; cat "$TMP/a2.log"; FAIL=1
fi

echo "== Fase B: salinan 0008 + sed perbaikan yang sama, 2x (diharapkan: LOLOS, LOLOS) =="
# Perbaikan yang sama seperti di 0008 (sed kini redundan — DROP IF EXISTS
# ganda tetap aman karena idempotent):
#   :293 create unique index ...            -> create unique index IF NOT EXISTS ...
#   :885 create trigger bookings_price_guard -> DROP TRIGGER IF EXISTS ... dulu
#   :947 create trigger users_insert_guard  -> DROP TRIGGER IF EXISTS ... dulu
#   :964 create view partner_profiles_public -> create OR REPLACE view ...
sed -e 's/^create unique index payments_proof_path_unique/create unique index if not exists payments_proof_path_unique/' \
    -e 's/^create trigger bookings_price_guard before insert on public.bookings/drop trigger if exists bookings_price_guard on public.bookings;\ncreate trigger bookings_price_guard before insert on public.bookings/' \
    -e 's/^create trigger users_insert_guard before insert on public.users/drop trigger if exists users_insert_guard on public.users;\ncreate trigger users_insert_guard before insert on public.users/' \
    -e 's/^create view public.partner_profiles_public/create or replace view public.partner_profiles_public/' \
    "$APP_DIR/supabase/migrations/0008_security_remediation.sql" > "$TMP/0008_patched.sql"
grep -n "if not exists payments_proof_path_unique\|drop trigger if exists bookings_price_guard\|drop trigger if exists users_insert_guard\|create or replace view public.partner_profiles_public" "$TMP/0008_patched.sql"
setup_db
if $PSQL_1TX -f "$TMP/0008_patched.sql" >"$TMP/b1.log" 2>&1; then
  say "B1 penerapan pertama (patched): LOLOS"
else
  say "B1 penerapan pertama (patched): GAGAL"; cat "$TMP/b1.log"; FAIL=1
fi
if $PSQL_1TX -f "$TMP/0008_patched.sql" >"$TMP/b2.log" 2>&1; then
  say "B2 penerapan kedua (patched): LOLOS — 4 perbaikan membuat penerapan ulang berhasil"
else
  say "B2 penerapan kedua (patched): GAGAL (usulan perbaikan BELUM cukup)"; cat "$TMP/b2.log"; FAIL=1
fi

echo "== Catatan batas uji =="
echo "[idempotency] Yang diuji: penerapan ulang PENUH pada DB yang sudah"
echo "[idempotency] berisi 0008 (skenario 'db push dijalankan 2x'). TIDAK diuji:"
echo "[idempotency] penerapan ulang setelah GAGAL di tengah file, dan"
echo "[idempotency] penerapan ulang dengan data produksi yang berubah."
echo "[idempotency] Sub-poin itu tetap PARTIAL/UNRESOLVED."

dropdb --if-exists "$DB" >/dev/null 2>&1
if [ "$FAIL" = 0 ]; then echo "[idempotency] LOLOS: 0008 dapat diterapkan 2x (A1, A2, B1, B2)"; exit 0;
else echo "[idempotency] GAGAL: ada penerapan 0008 yang gagal"; exit 1; fi
