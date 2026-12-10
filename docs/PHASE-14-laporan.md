# PHASE-14 — Pembayaran QRIS Shopee (SEWAAN)

## Summary

- Checkout sekarang menawarkan Tunai + QRIS Shopee (merchant
  "SEWAAN - HOME SERVICE"). Pilihan Transfer Bank (Manual)
  dihapus dari checkout — sesuai keputusan yang dikunci Riki
  10 Des 2026 08:58 WIB. Rekening dummy BCA/BRI tidak lagi
  ditampilkan di mana pun pada alur pesan baru.
- Halaman "Bayar dengan QRIS" menampilkan kode QR ASLI merchant
  (dibundel di aplikasi, hasil potong dari poster yang dikirim
  Riki 10 Des 2026 21:09 WIB) + nominal PERSIS yang harus
  dibayar + tombol "Saya Sudah Bayar". Pelanggan scan QR dengan
  aplikasi apa pun yang mendukung QRIS, isi nominal, bayar, lalu
  ketuk tombol itu. Status tetap menunggu sampai ADMIN
  mengonfirmasi di modul Pembayaran — TIDAK ada konfirmasi
  otomatis di v1.
- Alur klaim memakai jalur yang sama dengan klaim transfer
  manual (`markTransferred`, mencatat `transfer_claimed_at`);
  fungsi itu method-agnostic, jadi tidak ada kode klaim baru.
- Untuk pesanan LAMA yang sudah memakai transfer manual,
  halaman transfer manual + klaimnya tetap ada dan tidak
  dihapus (dipakai `payment_page.dart`); yang dihapus hanya
  pilihan transfer di checkout baru.

## QR merchant — sumber dan verifikasi

- Poster asli dikirim Riki 10 Des 2026 21:09 WIB (JPEG
  1080x1521). Decode zbarimg: QR statis (tanpa nominal
  tertanam — pelanggan isi nominal sendiri), NMID
  `ID1026659738474`, merchant SEWAAN, Tangerang 15127, via
  ShopeePay (`ID.CO.SHOPEE.WWW`, ID 93600918).
- Gambar yang dibundel di aplikasi dipotong dari poster ke
  persegi 700x700 (kotak QR + margin putih), file
  `assets/qris/qris-sewaan-home-service.jpg`, terdaftar di
  `pubspec.yaml`. Potongan ini di-decode ulang SEBELUM masuk
  repo dan SESUDAH masuk APK — keduanya menghasilkan payload
  yang sama persis dengan poster:
  `00020101021126610016ID.CO.SHOPEE.WWW01189360091800244104300208244104300303UMI51440014ID.CO.QRIS.WWW0215ID10266597384740303UMI5204769953033605802ID5906SEWAAN6009TANGERANG61051512762070703A016304DA73`
- Sumber gambar di halaman: (1) URL dari `platform_settings`
  (kunci `qris_shopee_qr_url`) bila admin suatu hari
  memasangnya — sebagai override; (2) aset bundel bila URL
  kosong — inilah yang dipakai di build peluncuran, jadi QR
  asli tampil tanpa langkah admin dan tanpa bergantung pada
  jaringan. Placeholder "kode QR belum dipasang" hanya muncul
  bila keduanya gagal — tidak pernah di build ini.
- TIDAK ADA kode QR palsu di mana pun pada ronde ini.

## Files changed

- `lib/features/payment/qris_payment.dart` (baru, dari
  `wip/qris-partial`) + konstanta aset `qrisQrAsset` dan
  komentar override: logika murni — nama merchant, gateway
  `shopee`, kunci setting, metode checkout `['cash', 'qris']`,
  kunci idempotensi `$bookingId:qris:1`, normalisasi URL,
  status halaman QRIS.
- `lib/features/payment/qris_payment_page.dart` (baru, dari
  `wip/qris-partial`) + fallback aset: memuat/membuat baris
  pembayaran QRIS, menampilkan QR + nominal + cara bayar,
  tombol "Saya Sudah Bayar" → `markTransferred`, keadaan
  "metode lain sudah dipilih", kartu "sudah dikonfirmasi
  lunas" bila admin sudah mengonfirmasi.
- `lib/data/repositories/payment_repository.dart` — tambah
  `createQrisPayment` (idempotent, kunci `$bookingId:qris:1`),
  `qrisPaymentForBooking`, `anyPaymentForBooking`, `qrisQrUrl`
  (baca `platform_settings`); `Payment.fromJson` kini membaca
  `transfer_claimed_at` (di `lib/data/models/payment.dart`).
- `lib/data/repositories/booking_repository.dart` —
  `createBooking` menangani `paymentMethod == 'qris'` dengan
  `createQrisPayment`.
- `lib/features/customer/checkout_page.dart` — radio "Transfer
  Bank (Manual)" diganti "QRIS (Shopee)"; setelah pesan dibuat,
  metode QRIS membuka `QrisPaymentPage` (bukan lagi
  `ManualTransferPage`); label "QRIS / VA / E-Wallet — segera
  hadir" yang dinonaktifkan dihapus.
- `assets/qris/qris-sewaan-home-service.jpg` (baru) — QR asli,
  700x700, 142.964 byte; terdaftar di `pubspec.yaml`.
- `supabase/migrations/0020_qris_payment.sql` (baru) + script
  `supabase/run-push-0020-qris-payment.sh` (baru) — lihat
  "ATTENTION" di bawah.
- `test/qris_payment_test.dart` (baru) — 10 test unit murni.
- `docs/PHASE-14-laporan.md` (baru) — laporan ini.
- Commit kode: `aba6b08`. Commit laporan: lihat "Release" di
  bawah.

## Build + APK verification

- `flutter test`: 81/81 lulus (10 test QRIS baru).
- `flutter analyze --no-fatal-infos`: 0 error, 0 warning
  (125 info — 2 info baru di file QRIS, keduanya info-level
  biasa: satu deprecation import material yang polanya sama
  dengan seluruh repo, satu prefer-const).
- Secret-scan pada diff: bersih. (Satu-satunya yang cocok
  pola secret adalah script push — prompt kata sandi
  tersembunyi + variabel password, pola yang sama dengan
  script push 0017–0019 yang sudah dipakai Riki; tidak ada
  nilai secret yang ditulis.)
- GitHub Actions run #48565274263 SUCCEEDED dalam 9m00s untuk
  commit `aba6b08`: Analyze lulus, Tests lulus, "Restore
  release keystore" lulus, kedua APK dibangun dan diunggah.
- Verifikasi independen dari artifact Actions, sebelum
  mengganti Release:

| APK | Size | SHA-256 | Package | Label |
| --- | ---: | --- | --- | --- |
| SEWAAN (consumer) | 62,146,310 | 7cb15ef532866e1fbbec7311af6d3ddfac295aaa563558dafbe53985b5217085 | com.example.sewaan | SEWAAN |
| SEWAAN MITRA (partner) | 62,105,438 | 52aa41ac5eb3bc9becebc5249c8709c42cb9921241c822823cba0e38cb3c999e | com.example.sewaan.mitra | SEWAAN MITRA |

- Kedua APK punya izin INTERNET, POST_NOTIFICATIONS, VIBRATE.
- `libapp.so` berbeda antar flavor (konsumen `256f9502…`,
  mitra `6a60315e…`) dan berbeda dari Phase 13
  (`26e3e397…` / `8d3966a2…`) — kode QRIS masuk ke kedua APK,
  entry point tidak tertukar.
- Aset QR TERBUKTI di dalam APK konsumen:
  `assets/flutter_assets/assets/qris/qris-sewaan-home-service.jpg`
  (142.964 byte, sama dengan file di repo), di-decode dari
  dalam APK dan menghasilkan payload yang sama persis dengan
  poster asli.
- Sidik jari sertifikat tanda tangan KEDUA APK SAMA:
  `5A:D9:35:68:6D:68:6D:1D:C1:DF:BB:43:3E:D9:19:11:F6:84:83:FD:63:AA:68:CD:B4:3D:C6:FD:6D:02:6B:11`
  (subject/issuer `C=ID, O=SEWAAN, OU=SEWAAN, CN=SEWAAN`) —
  sama dengan keystore tetap. Update dari APK Phase 13 bisa
  langsung menimpa tanpa uninstall.

## Release

- Aset Release `v0.1-sewaan` diganti dengan kedua APK
  terverifikasi ini (nama file tidak berubah).
- Tautan stabil terverifikasi TANPA login: keduanya HTTP 200,
  ukuran + SHA-256 sama persis dengan APK terverifikasi.
  - https://github.com/mencedel51-spec/sewaan-app/releases/download/v0.1-sewaan/sewaan-konsumen.apk
  - https://github.com/mencedel51-spec/sewaan-app/releases/download/v0.1-sewaan/sewaan-mitra.apk

## ATTENTION — EMPAT migrasi MASIH belum masuk cloud

- Migrasi 0017 (landmark alamat tersimpan), 0018 (nama
  pelanggan untuk mitra), 0019 (thread Bantuan mitra), dan
  **0020 (kebijakan RLS QRIS + slot URL QR)** belum di-push ke
  cloud. **Tanpa migrasi 0020, pembuatan pembayaran QRIS
  DITOLAK RLS** — pelanggan memilih QRIS di checkout baru akan
  gagal membuat baris pembayaran, dan tombol "Saya Sudah
  Bayar" juga ditolak.
- Satu push menerapkan keempatnya sekaligus; Riki menjalankan
  satu perintah dengan kata sandi DB (jalankan SEBELUM memakai
  APK baru):

```sh
./supabase/run-push-0017-saved-address-landmark.sh
```

- Bahkan setelah migrasi 0020 masuk, konfirmasi admin
  ujung-ke-ujung masih menunggu Edge Function
  `confirm-manual-payment` di-deploy (sama seperti klaim
  transfer manual). Jadi sampai fungsi itu di-deploy, pesanan
  QRIS yang sudah dibayar pelanggan tetap berstatus menunggu
  di modul Pembayaran admin — admin belum bisa mengonfirmasi
  lunas dari aplikasi.

## Keterbatasan yang masih diketahui

- Halaman QRIS belum diuji di perangkat (tidak ada pengujian
  perangkat di ronde ini); verifikasi adalah test unit +
  analyze + build Actions + verifikasi APK (termasuk decode
  QR dari dalam APK). Uji pesan + bayar QRIS pertama adalah
  langkah pertama saat Riki mencoba build ini — dan hanya
  bisa jalan penuh setelah migrasi 0020 di-push.
- QR ini statis tanpa nominal tertanam: pelanggan WAJIB isi
  nominal PERSIS seperti yang ditampilkan aplikasi. Bila
  pelanggan salah isi nominal, admin yang memeriksa klaim
  harus melihat selisihnya.

## Next

- Pin lokasi di checkout, lalu KONTRAKAN.
