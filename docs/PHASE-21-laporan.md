# PHASE-21 — Foto Depan Rumah di checkout (SEWAAN)

## Summary

- Antrean lama item 3: pelanggan boleh melampirkan SATU foto
  tampak depan rumah saat checkout — opsional, bukan wajib.
- Di checkout ada bagian baru "Foto Depan Rumah (opsional)" di
  bawah pin lokasi: pilih foto dari galeri, tampil pratinjau,
  bisa ganti atau hapus sebelum pesanan dibuat.
- Foto diunggah ke bucket `booking_house_photos` SEBELUM pesanan
  dibuat, di folder pelanggan sendiri (`<uid>/<timestamp>.jpg`),
  lalu URL publiknya tersimpan di `bookings.house_photo_url`
  bersama pesanan. Mengunggah dulu menghindari butuh policy
  UPDATE sesudah pesanan dibuat.
- Mitra pemilik pesanan melihat foto di detail pesanan ("FOTO
  DEPAN RUMAH", di antara patokan rumah dan pin lokasi): gambar
  200px, ketuk untuk melihat besar (dialog + zoom). Bila foto
  gagal dimuat, tampil pesan jujur "Foto tidak bisa dimuat. Cek
  koneksi lalu buka lagi." — bukan layar kosong.
- Bila unggah foto gagal, submit dibatalkan dengan pesan jujur —
  pelanggan bisa hapus foto lalu lanjut tanpa foto. Checkout
  tanpa foto tidak berubah sama sekali.
- Bila migrasi 0025 belum didorong dan pelanggan melampirkan
  foto, insert gagal dengan pesan yang jelas ("pengaturan
  database belum diperbarui"), bukan error mentah.

## Migrasi 0025 (PERLU didorong Riki)

- `supabase/migrations/0025_house_photo.sql` (baru):
  - `alter table public.bookings add column if not exists house_photo_url text;`
  - Bucket publik `booking_house_photos` + policy baca publik
    dan tulis hanya ke folder pengguna sendiri — pola yang sama
    dengan `kontrakan_photos` (migrasi 0022).
- Script: `supabase/run-push-0025-house-photo.sh` (baru) — dan
  script gabungan `supabase/run-push-0025-0026.sh` (dibuat di
  Phase 22) yang mendorong 0025 + 0026 sekaligus. **Riki
  menjalankan script gabungan itu** (lihat laporan Phase 22).
- Sampai migrasi didorong, fitur foto belum jalan di cloud;
  checkout tanpa foto tetap jalan normal.
- Privasi: bucket publik-baca seperti kontrakan_photos — foto
  hanya bisa ditemukan lewat baris bookings yang dilindungi RLS
  (pemilik pesanan + admin); nama file memakai timestamp
  sehingga URL tidak bisa ditebak.

## Files changed

- `supabase/migrations/0025_house_photo.sql` (baru): kolom +
  bucket + policy di atas.
- `supabase/run-push-0025-house-photo.sh` (baru): script push
  psql untuk 0025 (pola 0017-0022 / 0023-0024).
- `lib/features/booking/house_photo.dart` (baru): logika murni
  — nama bucket, ekstensi aman (jpg/jpeg/png/webp, default
  jpg), dan path `<uid>/<timestamp>.<ext>`.
- `lib/data/models/booking.dart`: field baru `housePhotoUrl`
  (nullable, dari `bookings.house_photo_url`).
- `lib/data/repositories/booking_repository.dart`:
  `createBooking` menerima `housePhotoUrl` opsional (hanya
  dikirim bila ada), dan `uploadHousePhoto` (pola yang sama
  dengan KontrakanRepository.uploadPhoto).
- `lib/features/customer/checkout_page.dart`: bagian pemilih
  foto (pilih/ganti/hapus + pratinjau), unggah sebelum
  createBooking, pesan gagal yang jujur.
- `lib/features/partner/partner_booking_detail_page.dart`:
  bagian "FOTO DEPAN RUMAH" + dialog perbesar.
- `test/house_photo_test.dart` (baru) — 4 test: ekstensi yang
  diizinkan, fallback jpg, format path, nama bucket.
- `docs/PHASE-21-laporan.md` (baru) — laporan ini.
- Commit kode: `0bb91d7`. Commit laporan: lihat "Release".

## Build + APK verification

- `flutter test`: 145/145 lulus (4 test foto baru).
- `flutter analyze --no-fatal-infos`: 0 error, 0 warning (140 info).
- Secret-scan pada diff: bersih.
- GitHub Actions run #48622375713 untuk commit `0bb91d7`:
  SUCCEEDED dalam 8m52s (Analyze lulus, Tests lulus, keystore
  lulus, kedua APK dibangun dan diunggah).
- Verifikasi independen dari artifact Actions, sebelum
  mengganti Release:

| APK | Size | SHA-256 | Package | Label |
| --- | ---: | --- | --- | --- |
| SEWAAN (consumer) | 62,752,782 | e9531266d3236a52a84ea5123ad13b863ec75384e3418044b0f9756d2d1ca88b | com.example.sewaan | SEWAAN |
| SEWAAN MITRA (partner) | 62,711,910 | 28952714987a19923237216340c32c3eb16e545e25317e1d96c8d59c3ff3e235 | com.example.sewaan.mitra | SEWAAN MITRA |

- `libapp.so` BERBEDA dari Phase 20 di kedua flavor
  (konsumen `ef9094cf…` vs `fbaf916a…`, mitra `0fa4efda…` vs
  `76eef1e9…`), jadi kode baru masuk ke kedua APK. Kedua
  `libapp.so` juga berbeda satu sama lain — entry point tidak
  tertukar.
- Kedua APK punya izin INTERNET, POST_NOTIFICATIONS, VIBRATE.
- Sidik jari sertifikat tanda tangan KEDUA APK SAMA:
  `5A:D9:35:68:6D:68:6D:1D:C1:DF:BB:43:3E:D9:19:11:F6:84:83:FD:63:AA:68:CD:B4:3D:C6:FD:6D:02:6B:11`
  (subject/issuer `C=ID, O=SEWAAN, OU=SEWAAN, CN=SEWAAN`) —
  sama dengan keystore tetap. Update dari APK Phase 20 bisa
  langsung menimpa tanpa uninstall.

## Release

- Aset Release `v0.1-sewaan` diganti dengan kedua APK
  terverifikasi ini (nama file tidak berubah).
- Tautan stabil terverifikasi TANPA login: keduanya HTTP 200,
  ukuran + SHA-256 sama persis dengan APK terverifikasi.
  - https://github.com/mencedel51-spec/sewaan-app/releases/download/v0.1-sewaan/sewaan-konsumen.apk
  - https://github.com/mencedel51-spec/sewaan-app/releases/download/v0.1-sewaan/sewaan-mitra.apk
- CATATAN: Release ini akan segera diganti lagi oleh build
  Phase 22 (perbaikan regresi 0023 + perbaikan suara 18b),
  yang dibangun di atas kode ini. Isi Phase 21 tetap ada di
  APK Phase 22.

## Keterbatasan yang masih diketahui

- Foto diverifikasi lewat test unit dan pemeriksaan kode —
  BUKAN lewat uji live di perangkat. Uji live yang masih
  menunggu Riki (setelah migrasi 0025 didorong): buat pesanan
  dengan foto depan rumah — mitra harus melihat foto di detail
  pesanan; buat pesanan tanpa foto — checkout tetap jalan dan
  detail mitra tidak menampilkan bagian foto.
- Bila checkout dibatalkan setelah foto diunggah, file foto
  bisa tertinggal yatim di bucket (pola yang sama dengan foto
  Kontrakan) — tidak mengganggu pesanan, hanya file sisa.
- Foto butuh internet untuk diunggah dan ditampilkan.

## Next

- Phase 22 (sudah dikerjakan, build menyusul): pulihkan aturan
  mitra di transition_booking (regresi 0023) + perbaikan suara
  18b. Setelah itu antrean lama: Info Pelanggan untuk Mitra →
  Urutkan Mitra → Radius Layanan → Tombol Darurat Mitra.
