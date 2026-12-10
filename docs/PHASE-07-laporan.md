# SEWAAN — Laporan Phase 07: Notifikasi Pelanggan (versi biasa)

Tanggal: 10 Desember 2026

## 1. Ringkasan

Pelanggan kini mendapat notifikasi lokal saat (1) mitra menerima pesanan, (2) mitra berangkat, dan (3) pesanan selesai.

Versi BIASA: channel terpisah `sewaan_order_updates` ("Pembaruan Pesanan") dengan `Importance.default` — tanpa bunyi keras, tanpa getar kuat, tanpa lampu. Ini berbeda dari channel mitra yang high/max: notifikasi pelanggan sengaja dibuat tenang, sekadar memberi kabar, bukan menuntut tindakan segera.

Mekanisme lokal Rp0: polling 30 detik + local notification, tanpa FCM, tanpa biaya server tambahan. Batasan yang jujur: bila aplikasi dimatikan total, tidak ada yang bisa membangunkan aplikasi tanpa FCM — notifikasi hanya bekerja selama aplikasi berjalan atau berada di latar belakang.

## 2. File yang dibuat/diubah

- `lib/core/customer_order_notifier.dart` (baru) — channel, pesan Bahasa Indonesia untuk ketiga pemicu, dan `detectUpdates` yang hanya bereaksi pada perubahan status.
- `test/customer_notification_test.dart` (baru) — 14 test.
- `lib/features/customer/customer_home_page.dart` (diubah) — polling pesanan pelanggan sendiri via `BookingRepository.myBookingsAsCustomer`, first poll langsung, seed status awal supaya tidak ada notifikasi basi, SnackBar default saat aplikasi terbuka, dan timer dibatalkan di `dispose`.
- `lib/main.dart` (diubah) — init notifier setelah `LocalNotifications.init`.

Tidak ada migrasi baru, dan tidak ada perubahan manifest (`POST_NOTIFICATIONS` dan `VIBRATE` sudah ada).

## 3. Test + analyze

- `flutter test`: 30/30 lulus — 14 test notifikasi pelanggan yang baru + 6 test kontras garansi + 10 test kontras pengaturan tampilan.
- `flutter analyze --no-fatal-infos`: 0 error, 0 warning (115 info, semua sudah ada sejak lama kecuali satu info baru yang sudah diperbaiki).
- Secret-scan pada file yang diubah: bersih — tidak ada JWT/token/kata sandi.
- Commit `9d343c7` ("SEWAAN: Notifikasi Pelanggan (versi biasa)", 4 file, 330 insersi) ter-push ke `main`.

## 4. Workflow

Langkah test di `.github/workflows/build-apks.yml` diubah dari hanya 2 file test kontras menjadi `flutter test` (semua test), supaya test notifikasi ikut dijalankan CI — commit `bc3ec71` ("SEWAAN: workflow jalankan semua test (termasuk notifikasi pelanggan)").

Run Actions #48479458600 BERHASIL penuh dalam 7m34s: Analyze lulus, Tests (kontras + notifikasi) lulus, dan kedua APK ter-build dan ter-upload sebagai artefak.

## 5. Verifikasi APK

Verifikasi dilakukan independen dari artefak Actions, sebelum ganti Release.

| APK | Ukuran (byte) | SHA-256 | Paket | Label |
| --- | --- | --- | --- | --- |
| SEWAAN konsumen | 61.560.326 | `11b0023546c23cab01843196122f4eb9a1233cf97c1ad093c430829bab5415c0` | `com.example.sewaan` | SEWAAN |
| SEWAAN MITRA | 61.535.838 | `5e9452ba3a06ebe41f0deca19b251504691b6e6acdc846abb0a37c2be76cf3a2` | `com.example.sewaan.mitra` | SEWAAN MITRA |

Catatan: ukuran byte sama persis dengan APK Phase 06, tetapi SHA-256 berbeda dan `libapp.so` berbeda dari Phase 06 maupun antar flavor — kode baru terbukti masuk ke kedua APK, dan entry point tidak tertukar. Kedua APK: izin `INTERNET` ada. Ikon konsumen S gradasi baru, mitra tetap biru (5 densitas mipmap berbeda).

## 6. Release

Aset Release `v0.1-sewaan` diganti dengan kedua APK terverifikasi ini (nama file tetap `sewaan-konsumen.apk` dan `sewaan-mitra.apk`).

Tautan stabil terverifikasi TANPA login: keduanya HTTP 200, ukuran dan SHA-256 sama persis dengan APK terverifikasi.

- https://github.com/mencedel51-spec/sewaan-app/releases/download/v0.1-sewaan/sewaan-konsumen.apk
- https://github.com/mencedel51-spec/sewaan-app/releases/download/v0.1-sewaan/sewaan-mitra.apk

## 7. Yang BELUM teruji di perangkat

Notifikasi pelanggan di HP (tiga pemicu), dan seluruh ronde ini di perangkat — belum teruji. Sesuai aturan Riki, pengujian di HP ditahan sampai seluruh antrean selesai; Riki JANGAN mengunduh/menguji dulu.

## 8. Berikutnya

Alamat Tersimpan — antrean berikutnya setelah ronde ini.
