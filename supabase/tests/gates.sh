#!/usr/bin/env bash
# SEWAAN — Gerbang uji BERSAMA (P2 — 5 Des 2026).
#
# Logika gerbang yang dipakai run_local_tests.sh DIEKSTRAK ke file ini agar
# test_gate_proof.sh menguji GERBANG AKTUAL yang sama — bukan salinan teks
# query gerbang (kelemahan lama: gate-proof menguji salinannya sendiri,
# sehingga gerbang runner bisa rusak tanpa ketahuan).
#
# CARA PAKAI: source file ini dari run_local_tests.sh maupun dari
# test_gate_proof.sh, lalu panggil fungsinya dengan nama DB + tabel hasil.
# Fungsi memakai psql dari PATH dan env PGHOST/PGPORT/PGUSER yang sama
# dengan runner. Setiap fungsi mengembalikan 0 bila gerbang lolos, 1 bila
# tidak, dan mencetak alasannya.
#
#   gate_no_failures <db> <tabel_hasil>
#       0 baris berstatus GAGAL di tabel hasil.
#   gate_nonempty <db> <tabel_hasil> <min> [exact]
#       Tabel hasil TIDAK BOLEH kosong (anti lolos-vacuous): jumlah baris
#       harus >= <min>; bila argumen ke-4 = "exact", harus tepat == <min>.
#       Gerbang ini menutup celah "file uji gagal total sebelum mencatat
#       satu pun baris, lalu gerbang GAGAL=0 lolos begitu saja".
#
# GERBANG AKHIR FILE UJI (DO ... RAISE EXCEPTION di ujung
# test_functional.sql / test_rls.sql) TIDAK diduplikasi di sini: itu lapis
# kedua yang hidup di dalam file uji itu sendiri, dan test_gate_proof.sh
# mengujinya dengan MENGEKSEKUSI TEKS ASLI DO-block yang dibaca dari file
# uji saat runtime (bukan salinan) — lihat test_gate_proof.sh.

# gate_no_failures <db> <tabel>
gate_no_failures() {
  local db="$1" table="$2"
  local n
  n="$(psql -v ON_ERROR_STOP=1 -q -t -A -d "$db" -c "select count(*) from $table where hasil = 'GAGAL';")" \
    || { echo "[gate] GAGAL membaca $table (db $db)"; return 1; }
  if [ "$n" = "0" ]; then
    echo "[gate] $table: 0 GAGAL — lolos"
    return 0
  fi
  echo "[gate] $table: $n GAGAL — gerbang MENOLAK"
  return 1
}

# gate_nonempty <db> <tabel> <min> [exact]
gate_nonempty() {
  local db="$1" table="$2" min="$3" exact="${4:-}"
  local n
  n="$(psql -v ON_ERROR_STOP=1 -q -t -A -d "$db" -c "select count(*) from $table;")" \
    || { echo "[gate] GAGAL membaca $table (db $db)"; return 1; }
  if [ -z "$n" ]; then
    echo "[gate] $table: jumlah baris tidak terbaca — gerbang MENOLAK"
    return 1
  fi
  if [ "$exact" = "exact" ]; then
    if [ "$n" -eq "$min" ]; then
      echo "[gate] $table: $n baris (tepat $min) — lolos"
      return 0
    fi
    echo "[gate] $table: $n baris, harap tepat $min — gerbang MENOLAK"
    return 1
  fi
  if [ "$n" -ge "$min" ]; then
    echo "[gate] $table: $n baris (>= $min) — lolos"
    return 0
  fi
  echo "[gate] $table: hanya $n baris, harap >= $min (tabel kosong/rusak?) — gerbang MENOLAK"
  return 1
}

# gate_exact_inventory <db> <tabel> <suite> <manifest>
#   (D-H1, FASE 1 — 6 Des 2026.) Membandingkan tabel hasil dengan MANIFEST
#   test_id (supabase/tests/test_inventory.txt) SECARA EKSAX, bukan dengan
#   lantai jumlah:
#     (a) setiap test_id manifest untuk <suite> HARUS ada tepat satu baris
#         berstatus LOLOS di tabel hasil (hilang/GAGAL/duplikat -> tolak);
#     (b) tidak boleh ada test_id di tabel hasil yang tidak ada di manifest
#         (tes baru yang belum didaftarkan -> tolak);
#     (c) tabel hasil kosong -> tolak (anti-vacuous; mengikuti gate_nonempty).
#   Format manifest: "<suite> <test_id>" per baris; "#" dan baris kosong
#   diabaikan; test_id boleh mengandung spasi (mis. "UJI 4a") — suite
#   adalah kata pertama, sisanya adalah test_id.
#   Gerbang ini MENGGANTIKAN lantai longgar (mis. ">= 98" untuk keamanan)
#   yang menyembunyikan penghapusan tes diam-diam. Bila gerbang ini
#   menolak setelah perubahan tes, JANGAN menaikkan angka di runner:
#   periksa dulu manifest (lihat header test_inventory.txt).
gate_exact_inventory() {
  local db="$1" table="$2" suite="$3" manifest="$4"
  if [ ! -f "$manifest" ]; then
    echo "[gate] manifest $manifest tidak ditemukan — gerbang MENOLAK"
    return 1
  fi
  local expected actual exp_n act_n
  expected="$(awk -v s="$suite" '$1 == s { sub(/^[^ ]+ /, ""); print }' "$manifest" | sort)"
  if [ -z "$expected" ]; then
    echo "[gate] suite '$suite' tidak ada di manifest $manifest — gerbang MENOLAK"
    return 1
  fi
  if [ -n "$(printf '%s\n' "$expected" | uniq -d)" ]; then
    echo "[gate] manifest mengandung test_id duplikat untuk suite '$suite': $(printf '%s\n' "$expected" | uniq -d | tr '\n' ' ')— gerbang MENOLAK"
    return 1
  fi
  exp_n="$(printf '%s\n' "$expected" | wc -l)"
  actual="$(psql -v ON_ERROR_STOP=1 -q -t -A -d "$db" -c "select test_id from $table order by test_id;")" \
    || { echo "[gate] GAGAL membaca $table (db $db)"; return 1; }
  if [ -z "$actual" ]; then
    echo "[gate] $table: tabel hasil KOSONG (harap $exp_n tes suite '$suite') — gerbang MENOLAK"
    return 1
  fi
  act_n="$(printf '%s\n' "$actual" | wc -l)"
  if [ "$act_n" != "$exp_n" ]; then
    echo "[gate] $table: $act_n baris, harap tepat $exp_n (suite '$suite') — gerbang MENOLAK"
    echo "[gate]   hanya di manifest: $(comm -23 <(printf '%s\n' "$expected") <(printf '%s\n' "$actual" | sort) | tr '\n' ' ')"
    echo "[gate]   hanya di tabel hasil: $(comm -13 <(printf '%s\n' "$expected") <(printf '%s\n' "$actual" | sort) | tr '\n' ' ')"
    return 1
  fi
  if ! diff <(printf '%s\n' "$expected") <(printf '%s\n' "$actual" | sort) >/dev/null; then
    echo "[gate] $table: daftar test_id tidak sama dengan manifest suite '$suite' — gerbang MENOLAK"
    echo "[gate]   hanya di manifest: $(comm -23 <(printf '%s\n' "$expected") <(printf '%s\n' "$actual" | sort) | tr '\n' ' ')"
    echo "[gate]   hanya di tabel hasil: $(comm -13 <(printf '%s\n' "$expected") <(printf '%s\n' "$actual" | sort) | tr '\n' ' ')"
    return 1
  fi
  local nfail
  nfail="$(psql -v ON_ERROR_STOP=1 -q -t -A -d "$db" -c "select count(*) from $table where hasil <> 'LOLOS';")" \
    || { echo "[gate] GAGAL membaca status $table (db $db)"; return 1; }
  if [ "$nfail" != "0" ]; then
    echo "[gate] $table: $nfail baris bukan LOLOS — gerbang MENOLAK"
    return 1
  fi
  echo "[gate] $table: $act_n/$exp_n test_id suite '$suite' cocok dengan manifest, semua LOLOS — lolos"
  return 0
}
