# PHASE-15 — Pin Lokasi di Checkout (SEWAAN)

## Summary

- Checkout sekarang punya peta (OpenStreetMap + flutter_map) di
  bagian "Pin Lokasi Rumah (opsional)": pelanggan menandai titik
  rumah dengan ketuk peta atau tombol "Gunakan lokasi saya"
  (GPS). Pin bisa digeser dengan ketuk ulang. Pin tersimpan
  BERSAMA pesanan (kolom baru `bookings.latitude` /
  `bookings.longitude`, migrasi 0021).
- Bila pelanggan memilih alamat tersimpan yang sudah punya pin,
  pin itu langsung tampil di peta. Bila pin digeser di checkout,
  pin pesanan inilah yang menang — baris alamat tersimpan TIDAK
  diubah. Bila pelanggan pilih "Alamat baru", peta mulai kosong.
- Pin TIDAK wajib: checkout tetap jalan tanpa pin (sama seperti
  patokan yang opsional).
- Di detail pesanan mitra, pin tampil sebagai peta kecil "Pin
  Lokasi Rumah" (ikon rumah) di atas tombol Navigasi, dan tombol
  Navigasi kini memakai koordinat pin ("lat,lng") bila ada —
  lebih akurat daripada alamat tertulis. Bila tidak ada pin,
  Navigasi tetap memakai alamat tertulis seperti sebelumnya.
- Privasi: pin hanya terlihat pelanggan pemilik, mitra pemilik
  pesanan, dan admin — lewat RLS `bookings` yang sudah ada.
  Tidak ada kebijakan RLS baru; tidak ada pihak lain yang bisa
  membaca pin.
- Bonus perbaikan di ronde ini: pusat peta awal
  `ServiceLocationPicker` dulu Yogyakarta (-7.7956, 110.3695)
  — salah untuk pengguna Sewan. Sekarang memakai konstanta
  aplikasi Kampung Sewan, Neglasari, Tangerang (-6.1541,
  106.6291). Perbaikan ini juga berlaku untuk peta pendaftaran
  mitra dan peta alamat tersimpan (keduanya memakai widget yang
  sama).

## Files changed

- `supabase/migrations/0021_booking_location.sql` (baru) +
  script `supabase/run-push-0021-booking-location.sh` (baru) —
  tambah kolom nullable `latitude` / `longitude`
  (`double precision`) ke `bookings`, beserta komentar kolom.
  Tidak ada tabel baru, tidak ada perubahan RLS.
- `lib/data/models/booking.dart` — tambah `latitude`,
  `longitude` (nullable, dibaca dari JSON), getter `hasPin`.
- `lib/data/repositories/booking_repository.dart` —
  `createBooking` menerima `latitude` / `longitude` opsional
  dan memasukkannya ke INSERT bila ada.
- `lib/features/booking/booking_location.dart` (baru) — logika
  murni: `hasOrderPin`, `navigationDestination` (pin menang
  atas alamat; alamat bila tanpa pin; null bila keduanya
  kosong), `formatPin`.
- `lib/features/customer/checkout_page.dart` — state pin
  (`_pinLat` / `_pinLng`); `_applySavedAddress` mengisi pin
  dari alamat tersimpan; `_clearSavedAddress` mengosongkan
  pin; bagian peta baru setelah kolom patokan (dengan
  `ValueKey` alamat terpilih supaya picker dibangun ulang
  dengan pin awal yang benar saat ganti alamat); `_submit`
  mengirim pin ke `createBooking`.
- `lib/features/maps/service_location_picker.dart` — tambah
  parameter label opsional (`title`, `subtitle`,
  `privacyNote`) supaya checkout bisa memakai teks pelanggan
  tanpa mengubah teks mitra di tempat lain; pusat peta awal
  dibetulkan ke Sewan (konstanta aplikasi).
- `lib/features/maps/sewaan_map.dart` — tambah `homeMarker`
  (ikon rumah emerald) untuk pin rumah pelanggan.
- `lib/features/partner/partner_booking_detail_page.dart` —
  `_navigationDestination` memakai logika murni (koordinat
  bila ada pin); bagian peta kecil "Pin Lokasi Rumah" di
  atas tombol Navigasi, hanya bila pesanan punya pin.
  Komentar lama ("bookings tidak punya kolom koordinat")
  diperbarui.
- `test/booking_location_test.dart` (baru) — 7 test unit murni.
- `docs/PHASE-15-laporan.md` (baru) — laporan ini.
- Commit kode: `2a9307e`. Commit laporan: lihat "Release" di
  bawah.

## Build + APK verification

- `flutter test`: 88/88 lulus (7 test pin lokasi baru).
- `flutter analyze --no-fatal-infos`: 0 error, 0 warning
  (125 info — sama dengan baseline Phase 14).
- Secret-scan pada diff: bersih.
- GitHub Actions run #48569247723 SUCCEEDED dalam 8m37s untuk
  commit `2a9307e`: Analyze lulus, Tests lulus, "Restore
  release keystore" lulus, kedua APK dibangun dan diunggah.
  (Satu `gh run watch` sempat terputus karena restart
  runtime VM — bukan kegagalan build; pengecekan ulang
  menunjukkan run tetap berjalan, dan watch kedua
  mengonfirmasi sukses.)
- Verifikasi independen dari artifact Actions, sebelum
  mengganti Release:

| APK | Size | SHA-256 | Package | Label |
| --- | ---: | --- | --- | --- |
| SEWAAN (consumer) | 62,146,310 | 08700468f11154567baca63c5dff9bee10784410b185c545fd72e74752e878b9 | com.example.sewaan | SEWAAN |
| SEWAAN MITRA (partner) | 62,236,510 | 192b1fbc0c8b34b3eebede815ded90d8273cced3e930b9171209435ffab00fbb | com.example.sewaan.mitra | SEWAAN MITRA |

- Catatan jujur soal ukuran: ukuran APK konsumen sama persis
  dengan Phase 14 (62.146.310 byte) — kebetulan karena
  perubahannya kecil di sisi konsumen. SHA-256 berbeda dan
  `libapp.so` BERBEDA dari Phase 14 di kedua flavor
  (konsumen `09dcfff1…` vs `256f9502…`, mitra `d2905faf…` vs
  `6a60315e…`), jadi binary-nya terbukti berubah dan kode
  baru masuk ke kedua APK. Kedua `libapp.so` juga berbeda
  satu sama lain — entry point tidak tertukar.
- Kedua APK punya izin INTERNET, POST_NOTIFICATIONS, VIBRATE.
- Sidik jari sertifikat tanda tangan KEDUA APK SAMA:
  `5A:D9:35:68:6D:68:6D:1D:C1:DF:BB:43:3E:D9:19:11:F6:84:83:FD:63:AA:68:CD:B4:3D:C6:FD:6D:02:6B:11`
  (subject/issuer `C=ID, O=SEWAAN, OU=SEWAAN, CN=SEWAAN`) —
  sama dengan keystore tetap. Update dari APK Phase 14 bisa
  langsung menimpa tanpa uninstall.

## Release

- Aset Release `v0.1-sewaan` diganti dengan kedua APK
  terverifikasi ini (nama file tidak berubah).
- Tautan stabil terverifikasi TANPA login: keduanya HTTP 200,
  ukuran + SHA-256 sama persis dengan APK terverifikasi.
  - https://github.com/mencedel51-spec/sewaan-app/releases/download/v0.1-sewaan/sewaan-konsumen.apk
  - https://github.com/mencedel51-spec/sewaan-app/releases/download/v0.1-sewaan/sewaan-mitra.apk

## ATTENTION — LIMA migrasi MASIH belum masuk cloud

- Migrasi 0017, 0018, 0019, 0020 (QRIS), dan **0021 (kolom
  pin lokasi)** belum di-push ke cloud. **Tanpa migrasi 0021,
  pin yang dipilih di checkout TIDAK tersimpan** (insert
  menolak kolom yang belum ada); tanpa migrasi 0020,
  pembuatan pembayaran QRIS ditolak RLS.
- Satu push menerapkan kelimanya sekaligus; Riki menjalankan
  satu perintah dengan kata sandi DB (jalankan SEBELUM memakai
  APK baru):

```sh
./supabase/run-push-0017-saved-address-landmark.sh
```

- Bahkan setelah migrasi masuk, konfirmasi admin QRIS
  ujung-ke-ujung masih menunggu Edge Function
  `confirm-manual-payment` di-deploy.

## Keterbatasan yang masih diketahui

- Peta checkout + peta pin mitra belum diuji di perangkat
  (tidak ada pengujian perangkat di ronde ini); verifikasi
  adalah test unit + analyze + build Actions + verifikasi
  APK. Uji pesan dengan pin adalah langkah pertama saat Riki
  mencoba build ini — dan hanya bisa jalan penuh setelah
  migrasi 0021 di-push.
- Pin memakai tile OpenStreetMap yang dimuat dari internet;
  tanpa internet, peta tidak tampil (pin tidak bisa
  ditandai), tapi checkout tetap jalan tanpa pin.

## Next

- KONTRAKAN — prioritas pertama setelah antrean ini, sesuai
  keputusan Riki 10 Des 18:11 WIB (termasuk halaman panduan
  mitra + pelanggan di dalam aplikasi, dari dua PDF panduan).
