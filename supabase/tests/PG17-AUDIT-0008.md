# Audit PG17 atas migrasi 0008 (P3d — 5 Des 2026)

Sumber: catatan migrasi resmi PostgreSQL 17,
https://www.postgresql.org/docs/17/release-17.html (diakses 5 Des 2026).
Lokal berjalan PostgreSQL 16; Cloud Supabase PostgreSQL 17.
**Tidak ada eksekusi di PG17 dalam audit ini — semua status di bawah
UNVERIFIED untuk perilaku PG17 aktual.** Audit ini hanya mencocokkan
konstruksi 0008 dengan daftar incompatibility resmi PG17.

## Incompatibility resmi PG17 vs konstruksi 0008

| # | Perubahan PG17 (resmi) | Relevansi dengan 0008 | Penilaian |
|---|---|---|---|
| 1 | Fungsi memakai safe `search_path` saat maintenance (`ANALYZE`, `CLUSTER`, `CREATE INDEX`, `CREATE MATERIALIZED VIEW`, `REFRESH`, `REINDEX`, `VACUUM`). Fungsi yang dipakai expression index / materialized view dan merujuk objek non-default tanpa search_path eksplisit akan gagal saat maintenance. | 24/24 fungsi 0008 dipin `search_path = ''` + kualifikasi skema penuh (A3). Index 0008 (`payments_proof_path_unique`, :231) adalah index kolom biasa — BUKAN expression index; tidak ada materialized view di 0008. | Tidak ditemukan dampak langsung. UNVERIFIED di PG17. |
| 2 | `interval`: `ago` hanya boleh di akhir; unit kosong tidak boleh berulang. | 0008 memakai `interval '72 hours'` (:320), `make_interval(mins => ...)` (:528), `interval '1 hour'` (:583). Tidak ada `ago`, tidak ada unit kosong. | Tidak ditemukan dampak. UNVERIFIED. |
| 3 | `SET SESSION AUTHORIZATION`: perilaku baru memakai status superuser session user **pada saat perintah dikeluarkan**, bukan pada saat koneksi. | Harness (`test_security_0008.sql`) selalu `RESET SESSION AUTHORIZATION` (kembali ke postgres superuser) sebelum `SET SESSION AUTHORIZATION` berikutnya — 20 set / 20 reset berpasangan, tidak ada dua SET berurutan tanpa RESET. Pola ini sesuai perilaku baru secara struktur. | Tidak ditemukan dampak pada pola saat ini. UNVERIFIED di PG17; waspada bila ada uji baru yang merangkai dua SET tanpa RESET. |
| 4 | Dihapus: `old_snapshot_threshold`, `db_user_namespace`, `adminpack`, `trace_recovery_messages`, `wal_sync_method = fsync_writethrough` (Windows). | Grep 0008: tidak ada satupun yang dipakai. | Tidak ada dampak. |
| 5 | Dihapus/diubah katalog: kolom `element_types.domain_default`; kolom `pg_stat_bgwriter` dipindah ke `pg_stat_io`; `pg_stat_statements.blk_read_time/blk_write_time` diganti nama; `pg_attribute.attstattarget` / `pg_statistic_ext.stxstattarget` default jadi NULL; `pg_collation.colliculocale` → `colllocale`; `pg_stat_progress_vacuum` ganti nama kolom. | 0008 hanya merujuk `pg_proc` / `pg_class` (komentar verifikasi :966-967) dan `pg_advisory_xact_lock` (:432) — tidak ada yang masuk daftar perubahan. Tes memakai `pg_policies`, `pg_indexes`, `pg_views` (stabil). | Tidak ditemukan dampak. UNVERIFIED. |
| 6 | Baru: privilege `MAINTAIN` / role `pg_maintain` untuk VACUUM/ANALYZE/REINDEX/dll. | 0008 tidak memakai / tidak membutuhkan. | Tidak ada dampak. |
| 7 | `pg_upgrade` kini mempertahankan logical replication slots; perubahan lain (SQL/JSON, streaming I/O, dll). | Tidak ada konstruksi 0008 yang memakai fitur tersebut. | Tidak ada dampak. |

## Kesimpulan

**Tidak ditemukan incompatibility PG17 yang diketahui dari dokumentasi
resmi yang mengenai konstruksi 0008.** Dua hal yang paling dekat —
maintenance `search_path` dan `SET SESSION AUTHORIZATION` — justru
sudah ditangani oleh desain 0008 (A3: pin `search_path=''` +
kualifikasi penuh; harness: RESET sebelum SET berikutnya).

**Status: UNVERIFIED.** Klaim "aman di PG17" TIDAK dibuat: tidak ada
server PG17 lokal untuk menjalankan suite. Prasyarat sebelum deploy:
jalankan `run_local_tests.sh` (atau setara) terhadap PostgreSQL 17 dan
catat hasilnya; bila Supabase Cloud memakai minor PG17 tertentu, catat
minor-nya. Perilaku Supabase-managed (PostgREST sebagai `authenticator`,
pooler, `request.jwt.claims`) tetap di luar cakupan audit ini.
