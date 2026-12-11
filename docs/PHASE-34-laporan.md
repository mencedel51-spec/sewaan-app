# PHASE-34 — Radius Layanan Mitra (SEWAAN)

## Summary

- Perintah Riki (11 Des 07:47 WIB): "Kerjakan saja semua yang
  sudah kita bahas tanpa perlu bertanya lagi" — kerjakan seluruh
  sisa antrean berurutan tanpa jeda.
- Kuncian Riki 9 Des 2026, 08:35 WIB (poin 11): mitra mengatur
  jarak maksimal orderan yang mau diterima (mis. 3 km dari
  rumahnya).
- Keputusan desain (detail kecil diputuskan sendiri, dicatat di
  sini):
  - Mitra mengatur di **Profil Mitra** (SEWAAN MITRA): pilihan
    Tanpa batas / 1 / 2 / 3 / 5 / 10 km. Default **Tanpa batas**
    — mitra lama tidak berubah perilakunya sampai mereka
    mengaturnya sendiri.
  - Penegakan di **daftar penawaran** (detail layanan): penawaran
    mitra yang jaraknya dari pelanggan melebihi radiusnya TIDAK
    tampil, dengan catatan jumlah yang disembunyikan. Ini titik
    penegakan yang tepat karena pelangganlah yang memilih mitra
    — mitra di luar radius tidak bisa dipesan, jadi tidak
    menerima orderannya.
  - Jarak dihitung server-side (RPC `nearest_partners`, 0011)
    dari posisi TERAKHIR HP pelanggan yang diketahui — TANPA
    prompt izin lokasi (pola yang sama dengan chip jarak Phase
    31). Bila lokasi pelanggan tidak diketahui ATAU jarak mitra
    tidak diketahui, penawaran tetap tampil — jangan menghukum
    mitra/pelanggan karena data yang tidak ada.
  - Batas UI 10 km (cukup untuk Sewan + sekitarnya); CHECK
    database mengizinkan sampai 100 km untuk fleksibilitas nanti.
  - Belum dibangun: penegakan di checkout berdasarkan pin lokasi
    (pin baru diketahui saat checkout; daftar penawaran sudah
    cukup untuk v1). Bila Riki memerintahkan, bisa ditambah nanti.

## Perbaikan

### 1. Kolom radius + view publik (migrasi 0030 — BARU)
- `supabase/migrations/0030_partner_service_radius.sql`:
  - `partner_profiles.max_service_radius_km` (numeric, null =
    tanpa batas) + CHECK (null atau 0 < radius <= 100).
  - View `partner_profiles_public` dibuat ulang dengan kolom
    yang sama, supaya aplikasi pelanggan bisa membaca radius
    tiap mitra (untuk menyaring daftar penawaran). Definisi lain
    view TIDAK berubah (security_barrier, hanya mitra
    terverifikasi, lat/lng tetap dibulatkan 2 desimal); grant
    select dipertahankan.
  - TIDAK ada perubahan policy/guard: policy update 0002 sudah
    mengizinkan mitra mengubah barisnya sendiri, dan trigger
    `guard_partner_profile_fields` (0002) hanya memblokir
    perubahan verification_status/verified_at/verified_by/
    rating_avg/rating_count/total_jobs oleh non-admin — kolom
    radius TIDAK ada di daftar itu.
- **Migrasi 0030 BELUM DI-CLOUD.** Riki harus menjalankan
  `bash supabase/run-push-0030.sh` di Termux (setelah 0029).
  Sebelum itu, pengaturan radius di Profil Mitra gagal disimpan
  (kolom belum ada) dan daftar penawaran tidak menyaring apa
  pun — semua fungsi aplikasi lain tetap jalan.
  - **Koreksi 11 Des 10:20 WIB:** 0030 SUDAH DI-CLOUD (Riki
    menjalankan ulang 10:16 WIB; diverifikasi langsung —
    `schema_migrations` berisi 0029 + 0030 dan kolom
    `max_service_radius_km` ada di tabel maupun view, di
    posisi terakhir). Fitur Radius kini aktif di cloud.

### 2. Pengaturan di Profil Mitra
- `lib/features/partner/partner_radius_control.dart` (baru):
  dropdown "Radius Layanan" + penjelasan ("Pelanggan di luar
  radius ini tidak akan melihat penawaranmu.").
- `lib/features/partner/partner_profile_page.dart`: kontrol
  ditampilkan di bawah Bio; nilai ikut tersimpan lewat
  `updateProfile` yang sudah ada (`'max_service_radius_km'`).
  Sebelum migrasi 0030, nilai terbaca null -> "Tanpa batas".

### 3. Penyaringan daftar penawaran
- `lib/core/partner_radius.dart` (baru): `filterOffersByRadius`
  (logika murni) + `partnerRadiusOptions` + `partnerRadiusLabel`.
  Aturan: tanpa radius -> tampil; jarak tidak diketahui ->
  tampil; jarak <= radius -> tampil (batas masih tampil);
  jarak > radius -> sembunyi. Daftar asli tidak diubah.
- `lib/data/models/partner.dart`: field baru
  `maxServiceRadiusKm` (nullable double, dari view).
- `lib/features/customer/service_detail_page.dart`:
  - Saat halaman dibuka, `_initRadiusDistances()` mencoba
    `Geolocator.getLastKnownPosition()` (tanpa prompt) lalu
    `nearestDistances` (RPC 0011). Gagal / tidak ada posisi ->
    tidak ada penyaringan (diam-diam, tanpa banner error —
    penyaringan ini best-effort).
  - Daftar disaring dulu menurut radius, lalu diurutkan (Phase
    33). Bila ada yang disembunyikan, tampil catatan "N mitra
    di luar radius layanan tidak ditampilkan." (warna tema
    onSurfaceVariant).
  - Perbaikan terkait Phase 33: jarak dari posisi TERAKHIR
    tidak boleh dipakai ulang untuk urutan Terdekat — flag baru
    `_distancesAreCurrent`; Terdekat selalu memakai posisi SAAT
    INI.
- Catatan proses: saat mengedit halaman detail layanan, sempat
  ada DUA `initState` (duplikat) — yang lama dihapus, hanya satu
  yang tersisa (memuat pesanan + jarak radius).
- Catatan proses: test awal gagal memuat karena `Finder.last`
  adalah properti, bukan metode (`.last`, bukan `.last()` —
  pelajaran yang sama seperti Phase 33); satu assert migrasi
  juga salah karena nama fungsi guard hanya disebut di komentar
  penjelas — assert diperbaiki (tidak ada `create trigger` /
  `create or replace function` di 0030).

## Files changed

- `supabase/migrations/0030_partner_service_radius.sql` (baru).
- `supabase/run-push-0030.sh` (baru).
- `lib/core/partner_radius.dart` (baru).
- `lib/features/partner/partner_radius_control.dart` (baru).
- `lib/data/models/partner.dart`: field `maxServiceRadiusKm`.
- `lib/features/partner/partner_profile_page.dart`: kontrol radius
  + simpan.
- `lib/features/customer/service_detail_page.dart`: jarak posisi
  terakhir + saring + catatan + flag `_distancesAreCurrent`.
- `test/partner_radius_test.dart` (baru) — 14 test: filter
  (dalam/batas/luar radius, jarak tidak diketahui, tanpa peta
  jarak, kosong), label + pilihan, parse model, dropdown
  (pilih 3 km / Tanpa batas, tidak overflow 360px, kontras
  terang + gelap), migrasi 0030 (kolom + CHECK, view + grant,
  tanpa policy/guard baru).
- `docs/PHASE-34-laporan.md` (baru) — laporan ini.
- Commit kode: `3687c7a`. Commit laporan: lihat "Release".

## Build + APK verification

- `flutter test`: 284/284 lulus (270 dasar Phase 33 + 14 test
  baru).
- `flutter analyze --no-fatal-infos`: 0 error, 0 warning (166
  info — semuanya info gaya yang sudah ada sebelumnya).
- Secret-scan pada diff: bersih.
- GitHub Actions run #48688850000 untuk commit `3687c7a`:
  SUCCEEDED (Analyze lulus, Tests lulus, keystore lulus, kedua
  APK dibangun dan diunggah). Kesimpulan run diperiksa langsung
  (`gh run view`: success, headSha 3687c7a).
- Verifikasi independen dari artifact Actions, sebelum
  mengganti Release:

| APK | Size | SHA-256 | Package | Label |
| --- | ---: | --- | --- | --- |
| SEWAAN (consumer) | 63,130,678 | 91c2f5b03898ae5730807f87ee291cb5523af5dfbf4ab17ae663394a41c7163e | com.example.sewaan | SEWAAN |
| SEWAAN MITRA (partner) | 63,155,346 | ba95b53ecc932d552df38dc928f4b23b2e7826f84d328ff776bef1bbb11cdd3b | com.example.sewaan.mitra | SEWAAN MITRA |

- `libapp.so` BERBEDA dari Phase 33 di kedua flavor
  (konsumen `6e8bc39d…` vs `12027f83…`, mitra `34a7fa04…` vs
  `8689379a…`). Kedua `libapp.so` juga berbeda satu sama lain —
  entry point tidak tertukar.
- Catatan: ukuran total APK mitra (63.155.346) kebetulan SAMA
  persis dengan Phase 33 — yang berubah adalah isinya (SHA-256
  APK dan hash `libapp.so` keduanya berbeda), jadi ini build
  baru yang sah, bukan artifact lama yang tertukar (fenomena
  yang sama seperti Phase 32).
- Kedua APK punya izin INTERNET, POST_NOTIFICATIONS, VIBRATE,
  dan ACCESS_NOTIFICATION_POLICY.
- Sidik jari sertifikat tanda tangan KEDUA APK SAMA:
  `5A:D9:35:68:6D:68:6D:1D:C1:DF:BB:43:3E:D9:19:11:F6:84:83:FD:63:AA:68:CD:B4:3D:C6:FD:6D:02:6B:11`
  (subject `C=ID, O=SEWAAN, OU=SEWAAN, CN=SEWAAN`) — sama dengan
  keystore tetap. Update dari APK Phase 33 bisa langsung menimpa
  tanpa uninstall.

## Release

- Aset Release `v0.1-sewaan` diganti dengan kedua APK
  terverifikasi ini (nama file tidak berubah; diunggah dengan
  nama file yang benar — pelajaran Phase 30).
- Tautan stabil terverifikasi TANPA login: keduanya terunduh,
  ukuran + SHA-256 sama persis dengan APK terverifikasi.
  - https://github.com/mencedel51-spec/sewaan-app/releases/download/v0.1-sewaan/sewaan-konsumen.apk
  - https://github.com/mencedel51-spec/sewaan-app/releases/download/v0.1-sewaan/sewaan-mitra.apk
- Catatan: tautan stabil ini akan diganti lagi oleh Phase 35
  (sudah dikode, commit `e22b1c0`) — laporan ini mendokumentasi
  APK Phase 34 pada saat diverifikasi.

## Keterbatasan yang masih diketahui

- Perbaikan diverifikasi lewat test + verifikasi APK — BUKAN
  lewat uji live di perangkat. Uji live yang masih menunggu
  Riki (setelah migrasi 0030 di-push DAN APK ini terpasang):
  1. Buka Profil Mitra -> pilih "3 km" -> Simpan -> buka lagi,
     pilihan tetap "3 km".
  2. Dari HP pelanggan, buka detail layanan yang sama: mitra
     dengan radius 3 km yang jaraknya >3 km tidak tampil, dan
     ada catatan "N mitra di luar radius layanan tidak
     ditampilkan."
  3. Ubah radius ke "Tanpa batas" -> mitra tampil lagi.
  4. Bila lokasi pelanggan tidak diketahui (GPS mati sejak
     lama), daftar tampil semua tanpa penyaringan.
- Uji live Phase 32 (kartu Info Pelanggan, butuh migrasi 0029),
  uji live Phase 33 (urutkan mitra), dan uji live ojol Phase 31
  masih menunggu Riki.

## Next

- Phase 35 — Tombol Darurat Mitra: SUDAH DIKODE (commit
  `e22b1c0`, test 296/296, analyze 0/0) — tombol DARURAT di
  Beranda Mitra + halaman Peringatan Darurat admin (migrasi
  0031). Build dipicu setelah ronde ini.
- Sesudah Phase 35: antrean peluncuran SELESAI. Rencana kerja
  baru Riki 11 Des 08:20 WIB: kerjakan sisa backlog SEWAAN satu
  per satu sampai habis, ~2 tugas/hari (daftar backlog dihitung
  ulang + dikirim Riki setelah peluncuran).
- Mode Lokasi TIDAK DIKERJAKAN (perintah 04:59 WIB dibatalkan
  Riki 05:00 WIB). Pendaftaran nomor HP DITOLAK Riki 11 Des
  07:43 WIB — jangan dibangun.
