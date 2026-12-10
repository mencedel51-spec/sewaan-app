# PHASE-24 — Toggle pengguna admin jalan lagi (SEWAAN)

## Summary

- Temuan dari laporan Phase 23: toggle aktif/nonaktif pengguna di
  Admin > Pengguna "kemungkinan gagal diam-diam" karena kebijakan
  RLS `users_update_own` hanya mengizinkan pemilik baris.
- **Koreksi (wajib dibaca): klaim itu SALAH.** Sebelum menulis
  satu baris perbaikan pun, kebijakan dan trigger diperiksa
  langsung di cloud — dan keduanya SUDAH mengizinkan admin.
  Penyebab sebenarnya ada di aplikasi: tombol Simpan SELALU
  memanggil Edge Function `admin-set-role` DULUAN, walau peran
  tidak berubah — dan fungsi itu TIDAK di-deploy, jadi
  pemanggilan selalu gagal dan update status sesudahnya tidak
  pernah berjalan. Perbaikan ronde ini murni aplikasi, TANPA
  migrasi (tidak ada script push, tidak ada yang perlu Riki
  jalankan dari Termux).

## Bukti live (11 Des 02:59 WIB, sebelum perbaikan)

- `pg_policies` (tabel users, UPDATE): `users_update_own`
  USING `(id = auth.uid() OR is_admin())`, WITH CHECK sama.
  Admin LULUS kedua ekspresi — kebijakan tidak pernah
  menghalangi admin mengubah pengguna lain.
- `pg_trigger` tabel users: `users_insert_guard`,
  `users_role_guard`, `users_updated_at` — semuanya aktif.
- Definisi live `guard_users_role_change()`: perubahan role /
  is_active DITOLAK kecuali `is_admin()` ATAU `is_internal()`
  ATAU `is_service_role()`. Admin lulus.
- Akun admin `mencedel51+admin@gmail.com` (UID
  `b3ab4f70-...`): `role='admin'`, `is_active=true` — jadi
  `is_admin()` benar untuk sesi admin.
- Daftar Edge Function cloud (Management API, status 200):
  **KOSONG.** `admin-set-role` TIDAK di-deploy. Sama seperti
  `confirm-manual-payment` — keduanya menunggu akses CLI yang
  masih mati.
- Alur lama di `admin_users_page.dart` (Simpan):
  1. `AdminApi.setUserRole(id, role)` — SELALU dipanggil,
     walau dropdown peran tidak disentuh. `functions.invoke`
     ke fungsi yang tidak ada melempar (404) → catch
     menampilkan error → langkah 2 tidak pernah jalan.
  2. `AdminApi.update('users', id, {'is_active': ...})` —
     tidak pernah tercapai.

## Perbaikan (kode aplikasi saja)

- Helper murni baru `adminUserSavePlan` (di
  `lib/features/admin/admin_service.dart`): mengembalikan
  `(updateActive, changeRole)` — hanya layanan yang
  benar-benar berubah yang dipanggil.
- Dialog Pengguna (`admin_users_page.dart`):
  - Peran awal + status awal disimpan (`initialRole`,
    `initialActive`); bila tidak ada yang berubah, dialog
    langsung ditutup tanpa panggilan apa pun.
  - Urutan dibalik: **status akun disimpan DULU**
    (`AdminApi.update`, sudah memverifikasi baris sejak
    Phase 23 — 0 baris = error, bukan sukses palsu), **baru
    peran** (`setUserRole`).
  - Bila perubahan peran gagal (fungsinya belum di-deploy),
    pesannya jujur: "Status akun tersimpan, tapi perubahan
    peran gagal — layanan admin-set-role belum aktif di
    server." Status yang sudah tersimpan tidak ikut batal.
- Audit jalur admin lain yang mengubah tabel users (sesuai
  perintah): hanya ada SATU — toggle ini
  (`admin_users_page.dart:89`). Jalur lain:
  - `ensureUserProfile` (insert baris sendiri saat masuk) —
    memakai `users_insert_own`, tidak terkait.
  - Profil pelanggan (update `avatar_url` baris sendiri) —
    memakai `users_update_own` untuk id sendiri, trigger
    hanya menjaga role/is_active — tidak terkait.
  - Chat/Auth — hanya SELECT. Tidak ada jalur rusak lain.

## Yang TIDAK berubah (batas ronde ini)

- **Perubahan peran tetap tidak bisa jalan** sampai Edge
  Function `admin-set-role` di-deploy. Deployment butuh
  Supabase CLI — aksesnya masih mati (sama seperti
  `confirm-manual-payment`). Bila Riki memulihkan akses CLI,
  deploy fungsi itu, dan perubahan peran langsung jalan tanpa
  perubahan aplikasi lagi.
- Dropdown peran di dialog masih menampilkan peran dari
  keberadaan profil mitra ('partner' bila punya profil,
  'customer' bila tidak) — BUKAN peran efektif dari metadata
  akun, karena aplikasi klien tidak bisa membaca metadata
  pengguna lain. Itu utang desain lama, bukan bagian ronde
  ini; dengan perbaikan ini, menyimpan tanpa menyentuh
  dropdown tidak lagi memanggil setUserRole, jadi tidak ada
  risiko demosi yang tidak disengaja.
- TIDAK ada migrasi 0028. Test `users_admin_policy_test.dart`
  mengunci pemahaman yang benar (users_update_own sudah
  mencakup admin) supaya tidak ada yang "memperbaiki" kebijakan
  ini dengan migrasi yang tidak perlu — atau menghapus klausul
  admin tanpa sadar.

## Files changed

- `lib/features/admin/admin_service.dart`:
  `adminUserSavePlan` (baru, murni).
- `lib/features/admin/admin_users_page.dart`: Simpan memakai
  rencana (status dulu, baru peran), pesan jujur per hasil.
- `test/admin_users_save_plan_test.dart` (baru) — 5 test:
  tidak berubah / hanya status / hanya peran / keduanya /
  diubah lalu dikembalikan.
- `test/users_admin_policy_test.dart` (baru) — 3 test membaca
  `0002_rls.sql`: users_update_own mencakup admin, guard
  mengizinkan admin, tidak ada kebijakan admin terpisah.
- `docs/PHASE-24-laporan.md` (baru) — laporan ini.
- Commit kode: `89c8322`. Commit laporan: lihat "Release".

## Build + APK verification

- `flutter test`: 171/171 lulus (8 test baru).
- `flutter analyze --no-fatal-infos`: 0 error, 0 warning (146 info).
- Secret-scan pada diff: bersih.
- GitHub Actions run #48635460707 untuk commit `89c8322`:
  SUCCEEDED dalam 7m37s (Analyze lulus, Tests lulus, keystore
  lulus, kedua APK dibangun dan diunggah).
- Verifikasi independen dari artifact Actions, sebelum
  mengganti Release:

| APK | Size | SHA-256 | Package | Label |
| --- | ---: | --- | --- | --- |
| SEWAAN (consumer) | 62,752,782 | aa410a516f3036f0d05ab9e855e2e420d496af5dcfeaca6f352988457b34d888 | com.example.sewaan | SEWAAN |
| SEWAAN MITRA (partner) | 62,777,446 | 949488a9e7241bf22f5532777e30fdc27a2c0403e9e22f2ab6f28cb36120bc8b | com.example.sewaan.mitra | SEWAAN MITRA |

- `libapp.so` BERBEDA dari Phase 23 di kedua flavor
  (konsumen `5858e9ac…` vs `c3ffb161…`, mitra `20542170…` vs
  `61cb3c4a…`), jadi kode baru masuk ke kedua APK. Kedua
  `libapp.so` juga berbeda satu sama lain — entry point tidak
  tertukar. (Ukuran APK sama persis dengan Phase 23 karena
  perubahan hanya di halaman admin; isi libapp.so membuktikan
  kode berubah.)
- Kedua APK punya izin INTERNET, POST_NOTIFICATIONS, VIBRATE.
- Sidik jari sertifikat tanda tangan KEDUA APK SAMA:
  `5A:D9:35:68:6D:68:6D:1D:C1:DF:BB:43:3E:D9:19:11:F6:84:83:FD:63:AA:68:CD:B4:3D:C6:FD:6D:02:6B:11`
  (subject/issuer `C=ID, O=SEWAAN, OU=SEWAAN, CN=SEWAAN`) —
  sama dengan keystore tetap. Update dari APK Phase 23 bisa
  langsung menimpa tanpa uninstall.

## Release

- Aset Release `v0.1-sewaan` diganti dengan kedua APK
  terverifikasi ini (nama file tidak berubah).
- Tautan stabil terverifikasi TANPA login: keduanya HTTP 200,
  ukuran + SHA-256 sama persis dengan APK terverifikasi.
  - https://github.com/mencedel51-spec/sewaan-app/releases/download/v0.1-sewaan/sewaan-konsumen.apk
  - https://github.com/mencedel51-spec/sewaan-app/releases/download/v0.1-sewaan/sewaan-mitra.apk

## Keterbatasan yang masih diketahui

- Toggle diperbaiki lewat test unit + pemeriksaan kebijakan
  live di cloud — BUKAN lewat uji live di perangkat. Uji live
  yang masih menunggu Riki (dengan APK ini, tanpa migrasi):
  1. Admin (akun mencedel51+admin) buka Pengguna → pilih
     satu pengguna uji → matikan "Akun aktif" → Simpan.
     Daftar harus menampilkan chip Nonaktif; cek ulang
     dengan membuka detailnya lagi (status harus tetap
     nonaktif, bukan kembali aktif).
  2. Aktifkan lagi pengguna yang sama → chip Nonaktif hilang.
  3. (Negatif) Pelanggan biasa TIDAK bisa mengubah pengguna
     lain — jalur ini hanya ada di halaman admin, jadi
     tidak ada tombolnya; bila suatu saat ada, RLS +
     trigger menolaknya (bukti: guard hanya mengizinkan
     admin/internal/service_role).
- Perubahan peran dari dialog yang sama MASIH menampilkan
  error jujur sampai `admin-set-role` di-deploy — itu
  perilaku yang diharapkan, bukan cacat baru.

## Next

- Phase 25 (sudah dikode, commit `fe8d914`): dialog alasan
  Tolak di daftar Pesanan — temuan uji live Riki 11 Des
  03:07 WIB (Tolak dari daftar mencatat placeholder
  'Mitra: rejected'). Build 25 dipicu setelah laporan ini.
- Sesudah itu antrean lama: Info Pelanggan untuk Mitra →
  Urutkan Mitra → Radius Layanan → Tombol Darurat Mitra.
