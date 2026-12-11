# PHASE-33 — Urutkan Mitra (SEWAAN)

## Summary

- Perintah Riki (11 Des 07:47 WIB): "Kerjakan saja semua yang
  sudah kita bahas tanpa perlu bertanya lagi" — kerjakan seluruh
  sisa antrean berurutan tanpa jeda.
- Kuncian Riki 9 Des 2026, 08:35 WIB (poin 10): di daftar mitra,
  pelanggan bisa mengurutkan: **Termurah / Terdekat / Rating
  Tertinggi**.
- Tidak ada migrasi baru di ronde ini — RPC `nearest_partners`
  (migrasi 0011) sudah ada di cloud.

## Perbaikan

### 1. Kontrol urutan di detail layanan
- `lib/features/customer/partner_sort_control.dart` — tiga chip
  di atas daftar mitra, di bawah judul "Pilih Mitra":
  **Termurah** (default), **Terdekat**, **Rating Tertinggi**.
- Warna eksplisit supaya kontras lolos di mode terang dan gelap:
  terpilih = teks putih di emerald; tidak terpilih = teks
  charcoal di mint muda (pasangan yang sama dengan kartu Info
  Pelanggan Phase 32). Kontras diuji di kedua mode.
- Selama jarak sedang dihitung, chip dinonaktifkan (tidak bisa
  diklik dua kali / pindah urutan sebelum data siap).

### 2. Logika urutan (murni, tanpa Supabase)
- `lib/core/partner_sort.dart` — `sortPartnerOffers`:
  - **Termurah** (default): harga penawaran naik. Ini sama
    dengan urutan database selama ini (order by price), jadi
    pelanggan yang tidak menyentuh kontrol tidak merasakan
    perubahan apa pun.
  - **Rating Tertinggi**: rating rata-rata turun; seri -> jumlah
    ulasan turun; seri lagi -> harga naik. Mitra tanpa rating
    jatuh paling bawah dengan sendirinya.
  - **Terdekat**: jarak (km) naik; seri -> harga naik. Mitra
    yang jaraknya TIDAK diketahui ditaruh paling bawah — BUKAN
    ditebak jaraknya.
  - Daftar asli tidak diubah (fungsi mengembalikan salinan).
- `formatDistanceKm`: di bawah 1 km -> meter ("±800 m"), 1 km
  ke atas -> km dengan koma Indonesia ("±1,2 km").

### 3. Terdekat — jarak server-side, jujur bila gagal
- `ServiceRepository.nearestDistances` (baru) memanggil RPC
  `nearest_partners` (0011): jarak dihitung server-side dari
  koordinat presisi mitra; yang dikembalikan hanya id mitra +
  jarak km (koordinat presisi tidak keluar dari server).
- Lokasi pelanggan baru diminta saat pertama kali memilih
  Terdekat (bukan saat halaman dibuka — supaya tidak ada prompt
  lokasi tanpa diminta). Pola mengikuti halaman pencarian:
  `LiveLocationService().currentPosition()`; bila GPS mati /
  izin ditolak -> `LocationPermissionException` -> pesan
  ditampilkan jujur dan urutan TETAP di pilihan lama (bukan
  daftar yang salah urut).
- Bila jarak mitra diketahui dan urutan Terdekat aktif, kartu
  penawaran menampilkan "±0,8 km dari kamu (perkiraan)" —
  dengan kata "(perkiraan)" karena jarak dihitung dari lokasi
  layanan mitra, bukan posisi live.
- Catatan yang sudah diketahui dari 0008: `lat_public` /
  `lng_public` (bulat 2 desimal, ≈ ±1,1 km) terlalu kasar untuk
  pengurutan jarak akurat — karena itu Terdekat TIDAK memakai
  koordinat bulat itu, melainkan RPC.
- Kartu `PartnerDistanceLabel` memakai warna tema
  (onSurfaceVariant) supaya kontras lolos di terang + gelap.

### 4. Catatan proses (pelajaran)
- `flutter analyze` sempat melaporkan error pada baris
  `distanceKm: _sort == PartnerSort.nearest ? _distances?[offer.partnerId] : null`
  — parser membaca `?[` di dalam ternary sebagai ternary
  bersarang. Diperbaiki dengan bentuk yang tidak ambigu
  (`_distances != null ? _distances![...] : null`).
- `formatDistanceKm(1.25)` menghasilkan "±1,3 km" (Dart
  membulatkan setengah ke atas) — ekspektasi test yang salah
  ("1,2") diperbaiki, bukan implementasinya.
- Test awal gagal karena `Finder.last` adalah properti, bukan
  metode — `find.text('3 km').last`, bukan `.last()`.

## Files changed

- `lib/core/partner_sort.dart` (baru): enum `PartnerSort` +
  label + `sortPartnerOffers` + `formatDistanceKm`.
- `lib/features/customer/partner_sort_control.dart` (baru):
  `PartnerSortControl` (chip) + `PartnerDistanceLabel`.
- `lib/data/repositories/service_repository.dart`:
  `nearestDistances` (RPC 0011, tanpa migrasi baru).
- `lib/features/customer/service_detail_page.dart`: state
  `_sort`/`_distances`/`_distanceBusy`/`_distanceError` +
  `_onSortSelected` + kontrol di atas daftar + label jarak di
  kartu penawaran.
- `test/partner_sort_test.dart` (baru) — 13 test: ketiga urutan
  (termasuk seri, tanpa rating, jarak tidak diketahui, daftar
  kosong), format jarak, ketukan chip, chip sibuk, kontras chip
  terang + gelap, label jarak, RPC 0011 sudah ada di cloud
  (assert pola SQL).
- `docs/PHASE-33-laporan.md` (baru) — laporan ini.
- Commit kode: `885129a`. Commit laporan: lihat "Release".

## Build + APK verification

- `flutter test`: 270/270 lulus (257 dasar Phase 32 + 13 test
  baru).
- `flutter analyze --no-fatal-infos`: 0 error, 0 warning (163
  info — semuanya info gaya yang sudah ada sebelumnya).
- Secret-scan pada diff: bersih.
- GitHub Actions run #48686456522 untuk commit `e984ffd`
  (kode Phase 32 + kode Phase 33 + laporan Phase 32):
  SUCCEEDED dalam 9m17s (Analyze lulus, Tests lulus, keystore
  lulus, kedua APK dibangun dan diunggah). Kesimpulan run
  diperiksa langsung (`gh run view`: success, headSha e984ffd).
- Verifikasi independen dari artifact Actions, sebelum
  mengganti Release:

| APK | Size | SHA-256 | Package | Label |
| --- | ---: | --- | --- | --- |
| SEWAAN (consumer) | 63,097,910 | f9b81e8f7a2ab93f3d89bd9e9aad7db61643a91a5210f5d6fea0de23906a4160 | com.example.sewaan | SEWAAN |
| SEWAAN MITRA (partner) | 63,155,346 | b39901a21de87692fc5aad01aeb534b883130f68cc3ff48b9e029e7a27e09a6d | com.example.sewaan.mitra | SEWAAN MITRA |

- `libapp.so` BERBEDA dari Phase 32 di kedua flavor
  (konsumen `12027f83…` vs `e4232548…`, mitra `8689379a…` vs
  `0095e530…`). Kedua `libapp.so` juga berbeda satu sama lain —
  entry point tidak tertukar.
- Kedua APK punya izin INTERNET, POST_NOTIFICATIONS, VIBRATE,
  dan ACCESS_NOTIFICATION_POLICY.
- Sidik jari sertifikat tanda tangan KEDUA APK SAMA:
  `5A:D9:35:68:6D:68:6D:1D:C1:DF:BB:43:3E:D9:19:11:F6:84:83:FD:63:AA:68:CD:B4:3D:C6:FD:6D:02:6B:11`
  (subject `C=ID, O=SEWAAN, OU=SEWAAN, CN=SEWAAN`) — sama dengan
  keystore tetap. Update dari APK Phase 32 bisa langsung menimpa
  tanpa uninstall.
- Catatan proses: saat mengganti Release, layanan VM sempat
  restart di tengah perintah upload+verifikasi. Setelah restart,
  diperiksa dulu apa yang sudah terjadi SEBELUM mengulang:
  aset Release ternyata SUDAH terganti (ukuran persis APK
  Phase 33) — upload tidak diulang, hanya verifikasi tautan
  stabil yang diulang dari awal (unduh ulang + cocokkan ukuran
  + SHA-256). Jangan pernah mengulang perintah yang efeknya
  belum diperiksa.

## Release

- Aset Release `v0.1-sewaan` diganti dengan kedua APK
  terverifikasi ini (nama file tidak berubah; diunggah dengan
  nama file yang benar — pelajaran Phase 30).
- Tautan stabil terverifikasi TANPA login: keduanya terunduh,
  ukuran + SHA-256 sama persis dengan APK terverifikasi.
  - https://github.com/mencedel51-spec/sewaan-app/releases/download/v0.1-sewaan/sewaan-konsumen.apk
  - https://github.com/mencedel51-spec/sewaan-app/releases/download/v0.1-sewaan/sewaan-mitra.apk
- Catatan: tautan stabil ini akan diganti lagi oleh Phase 34
  (sudah dikode) — laporan ini mendokumentasi APK Phase 33
  pada saat diverifikasi.

## Keterbatasan yang masih diketahui

- Perbaikan diverifikasi lewat test + verifikasi APK — BUKAN
  lewat uji live di perangkat. Uji live yang masih menunggu
  Riki (setelah APK ini terpasang):
  1. Buka detail layanan -> tiga chip tampil, Termurah aktif
     secara default; urutan sama seperti sebelum ronde ini.
  2. Pilih Rating Tertinggi -> mitra rating tertinggi di atas;
     mitra tanpa rating di bawah.
  3. Pilih Terdekat -> izinkan lokasi -> urutan berubah ke yang
     terdekat; kartu menampilkan "±X km dari kamu
     (perkiraan)".
  4. Pilih Terdekat dengan GPS mati / izin ditolak -> pesan
     kesalahan tampil jujur dan urutan tetap di pilihan lama.
  5. Pilih Termurah lagi setelah Terdekat -> kembali ke urutan
     harga.
- Uji live Phase 32 (kartu Info Pelanggan, butuh migrasi 0029
  di-push dulu) dan uji live ojol Phase 31 masih menunggu Riki.

## Next

- Phase 34 — Radius Layanan Mitra: SUDAH DIKODE (migrasi 0030
  + pengaturan radius di Profil Mitra + penyaringan daftar
  penawaran; test 284/284, analyze 0/0) — build dipicu setelah
  ronde ini.
- Sesudah itu: Phase 35 Tombol Darurat Mitra (terakhir dari
  antrean ini).
- Mode Lokasi TIDAK DIKERJAKAN (perintah 04:59 WIB dibatalkan
  Riki 05:00 WIB). Pendaftaran nomor HP DITOLAK Riki 11 Des
  07:43 WIB — jangan dibangun.
