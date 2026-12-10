# PHASE-17 — Gate Terima untuk pesanan non-tunai (SEWAAN)

## Summary

- Temuan uji Riki 11 Des 00:49 WIB (terverifikasi di cloud):
  pesanan SWN-20261211-0001, Urut/Pijit Rp75.000, QRIS, payment
  status unpaid, booking status accepted — mitra bisa Terima bahkan
  Berangkat sebelum uang masuk, padahal QRIS/transfer seharusnya
  bayar di muka.
- Penyebab: `transition_booking()` (migrasi 0003) mengizinkan
  pending -> accepted oleh mitra pemilik TANPA cek pembayaran.
  Tunai memang begitu (bayar di akhir). QRIS/transfer tidak.
- Aturan baru (DIKUNCI Riki 11 Des 00:51 WIB): mitra TIDAK bisa
  Terima pesanan non-tunai (qris/bank_transfer) sebelum pelanggan
  mengklaim sudah bayar (payments.transfer_claimed_at terisi, dari
  tombol "Saya Sudah Bayar"). Tunai tidak berubah.
- Gate memakai KLAIM pelanggan, BUKAN konfirmasi admin — Edge
  Function confirm-manual-payment BELUM di-deploy, jadi konfirmasi
  admin tetap menunggu itu (di luar ronde ini).

## Files changed

- `supabase/migrations/0023_accept_requires_payment_claim.sql` (baru):
  CREATE OR REPLACE atas `transition_booking()` dengan isi yang SAMA
  PERSIS seperti migrasi 0003, ditambah SATU blok gate di cabang
  pending -> accepted (bila ada baris payments non-tunai dengan
  transfer_claimed_at null, tolak dengan exception). Migrasi 0003
  TIDAK diubah. Kesamaan isi di luar blok gate sudah dibuktikan
  dengan diff otomatis (panjang fungsi sama persis, 7999 karakter).
- `supabase/run-push-0023-accept-gate.sh` (baru) + script gabungan
  `supabase/run-push-0023-0024.sh` (baru, mendorong 0023 + 0024
  sekaligus — lihat "Attention"). Script lama 0017-0022 TIDAK diubah.
- `lib/features/booking/accept_gate.dart` (baru) — logika murni yang
  sama dengan gate database, untuk UI.
- `lib/data/repositories/partner_repository.dart` — metode baru
  `paymentClaims(bookingIds)`: peta bookingId -> waktu klaim
  pelanggan (null = ada baris pembayaran tapi belum diklaim).
- `lib/features/partner/partner_booking_detail_page.dart` — tombol
  Terima nonaktif + penjelasan "Menunggu pembayaran pelanggan" bila
  gate menahan; bila pelanggan sudah klaim, tampil "Pelanggan sudah
  mengklaim bayar — pesanan bisa diterima."
- `lib/features/partner/partner_orders_page.dart` — gate yang sama
  di daftar Pesanan mitra (tombol Terima per kartu + penjelasan).
- UI TIDAK memblokir bila status klaim tidak bisa dimuat (mis. tidak
  ada baris pembayaran yang tercatat): database tetap penegak
  sesungguhnya; UI hanya cermin.
- `test/accept_gate_test.dart` (baru) — 8 test unit murni.
- `docs/PHASE-17-laporan.md` (baru) — laporan ini.
- Commit kode: `bb2a1a2` (migrasi 0023) + `e3a9281` (UI + repo +
  test). Commit laporan: lihat "Release" di bawah.

## Build + APK verification

- `flutter test`: 110/110 lulus (8 test gate baru, dihitung sebelum
  ronde berikutnya menambah test).
- `flutter analyze --no-fatal-infos`: 0 error, 0 warning (139 info).
- Secret-scan pada diff: bersih.
- GitHub Actions run #48610639459 untuk commit `e3a9281`:
  - Percobaan PERTAMA GAGAL (1m50s): Gradle tidak bisa mengunduh
    `kotlin-gradle-plugins-bom-2.2.20.pom` dari Maven Central —
    `Received status code 429 from server: Too Many Requests`.
    Analyze + Tests di run itu lulus; yang gagal hanya langkah
    build APK konsumen. Tidak ada perubahan ronde ini yang menyentuh
    konfigurasi Gradle — ini masalah jaringan sementara di sisi
    runner GitHub/Maven, bukan kesalahan kode.
  - Percobaan ulang SATU KALI (`gh run rerun --failed`, hanya job
    yang gagal) SUCCEEDED dalam 8m43s: Analyze lulus, Tests lulus,
    keystore lulus, kedua APK dibangun dan diunggah.
  - Pelajaran: perintah pantau build yang lama (`... | tail -5`)
    menyembunyikan kode gagal (yang terbaca kode `tail`, bukan kode
    build). Sejak ronde ini, pemantauan memakai `gh run watch
    --exit-status` tanpa pipe, dan kesimpulan run selalu diperiksa
    ulang dengan `gh run view` sebelum melapor lulus.
- Verifikasi independen dari artifact Actions, sebelum
  mengganti Release:

| APK | Size | SHA-256 | Package | Label |
| --- | ---: | --- | --- | --- |
| SEWAAN (consumer) | 62,687,202 | 7c74a9eac027d65c3ba4196107ca715e5c18e9c06ea71d1762bc2c8d8b6ab4a6 | com.example.sewaan | SEWAAN |
| SEWAAN MITRA (partner) | 62,662,714 | 32e14ff6b3cd8b6064713a23f192325b9fa02395d3b8d560942d9d88bce6ae98 | com.example.sewaan.mitra | SEWAAN MITRA |

- Ukuran konsumen sama persis dengan Phase 16 (62.687.202), tetapi
  SHA-256 berbeda dan `libapp.so` berbeda, jadi kode baru masuk.
- `libapp.so` BERBEDA dari Phase 16 di kedua flavor
  (konsumen `5651edbd…` vs `979eef6d…`, mitra `8ffc253c…` vs
  `695b13e9…`), jadi kode baru masuk ke kedua APK. Kedua
  `libapp.so` juga berbeda satu sama lain — entry point tidak
  tertukar.
- Kedua APK punya izin INTERNET, POST_NOTIFICATIONS, VIBRATE.
- Sidik jari sertifikat tanda tangan KEDUA APK SAMA:
  `5A:D9:35:68:6D:68:6D:1D:C1:DF:BB:43:3E:D9:19:11:F6:84:83:FD:63:AA:68:CD:B4:3D:C6:FD:6D:02:6B:11`
  (subject/issuer `C=ID, O=SEWAAN, OU=SEWAAN, CN=SEWAAN`) —
  sama dengan keystore tetap. Update dari APK Phase 16 bisa
  langsung menimpa tanpa uninstall.

## Release

- Aset Release `v0.1-sewaan` diganti dengan kedua APK
  terverifikasi ini (nama file tidak berubah).
- Tautan stabil terverifikasi TANPA login: keduanya HTTP 200,
  ukuran + SHA-256 sama persis dengan APK terverifikasi.
  - https://github.com/mencedel51-spec/sewaan-app/releases/download/v0.1-sewaan/sewaan-konsumen.apk
  - https://github.com/mencedel51-spec/sewaan-app/releases/download/v0.1-sewaan/sewaan-mitra.apk

## ATTENTION — migrasi 0023 + 0024 BELUM masuk cloud

- Gate ini TIDAK AKTIF sebelum migrasi 0023 di-push. Tanpa 0023,
  mitra tetap bisa Terima pesanan QRIS yang belum dibayar (celah
  masih terbuka). Tanpa 0024, halaman Kontrakan masih gagal 42501
  (lihat laporan perbaikan GRANT di bawah — migrasi 0024 sudah
  disiapkan di commit `6555da4`, tanpa APK baru).
- Satu perintah mendorong keduanya (script baru, script lama
  0017-0022 TIDAK diubah):

```sh
./supabase/run-push-0023-0024.sh
```

- Bahkan setelah migrasi masuk, konfirmasi admin QRIS
  ujung-ke-ujung masih menunggu Edge Function
  `confirm-manual-payment` di-deploy.

## Perbaikan terkait (di luar APK ini)

- GRANT tabel Kontrakan (migrasi 0024, commit `6555da4`):
  `GRANT SELECT, INSERT, UPDATE, DELETE` atas kontrakan_listings +
  kontrakan_orders ke authenticated — memperbaiki error 42501 di
  "Kontrakan Saya" dan "Tambah Listing". Tidak butuh APK baru.
- Pesan error jujur 42501 (commit `11fdcd8`): `SewaanErrorMessages`
  kini memetakan 42501 ke "Izin database belum diberikan (42501)..."
  — TIDAK ADA di APK ronde ini (commit itu masuk setelah build
  dipicu); ikut build APK berikutnya (ronde notifikasi, Phase 18).

## Keterbatasan yang masih diketahui

- Gate database diverifikasi lewat kode + diff fungsi + test unit
  UI — BUKAN lewat uji live di cloud. Uji live membutuhkan pesanan
  QRIS BARU: tanpa klaim, Terima harus ditolak (DB + UI); setelah
  pelanggan ketuk "Saya Sudah Bayar", Terima harus berhasil; pesanan
  tunai tetap bisa Terima tanpa klaim. Pesanan SWN-20261211-0001
  sudah berstatus accepted sehingga TIDAK bisa dipakai untuk menguji
  ulang gate ini.
- Pesanan QRIS yang pembayarannya kedaluwarsa (status expired, belum
  diklaim) tetap tertahan gate sampai pelanggan membayar ulang /
  memesan ulang — perilaku yang disengaja untuk v1, sama seperti
  pesanan yang ditolak mitra.
- Gate ini menahan Terima, bukan Berangkat: setelah Terima (yang
  berarti sudah ada klaim), alur Berangkat -> Mulai -> Selesai tidak
  berubah.

## Next

- Phase 18: notifikasi keras mitra persisten (SharedPreferences) —
  pesanan yang masuk saat aplikasi tutup tidak lagi tertelan seed
  polling. Batasan jujur: aplikasi yang dimatikan total tetap tidak
  bisa dibangunkan tanpa FCM.
- Setelah itu antrean lama: ETA → Pengingat Penilaian → Foto Depan
  Rumah → Info Pelanggan → Urutkan Mitra → Radius → Tombol Darurat.
