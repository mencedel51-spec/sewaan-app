# Phase 5 — Laporan (7 Des 2026)

Lanjutan pengembangan APK SEWAAN. Semua perubahan dibiarkan uncommitted;
tidak ada commit/push, tidak ada perubahan migrasi 0001-0008 atau seed.sql,
tidak ada deploy Edge Function, dan tidak ada perubahan data seed di cloud.

## 1. Perbaikan overflow kartu kategori (Beranda)

Penyebab: grid kategori memakai `childAspectRatio: 1.25` sehingga tinggi sel
terlalu pendek untuk isinya (padding 16 + ikon 32 + `Spacer()` + nama tanpa
batas baris + deskripsi 2 baris). `Spacer()` tidak bisa mengecilkan konten,
sehingga teks meluber ke bawah kartu: "BOTTOM OVERFLOWED BY 23/49 PIXELS".

Perbaikan (`lib/features/customer/customer_home_page.dart`):

- `childAspectRatio` 1.25 -> 0.85 (sel lebih tinggi).
- Padding kartu 16 -> 12, ikon 32 -> 28, `Spacer()` diganti
  `SizedBox(height: 10)` agar konten tidak dipaksa mengisi sel.
- Nama kategori dibatasi `maxLines: 2` + ellipsis (sebelumnya tanpa batas).
- Deskripsi tetap `maxLines: 2` + ellipsis.

## 2. Kata ikonik "Sewa ..." (label tampilan saja)

Pendekatan: helper display-only `sewaLabel()` di `lib/core/sewa_label.dart`.
Nama di cloud/seed TIDAK diubah (tanpa migrasi, tanpa menulis ke tabel
`categories`). Aturan: nama yang sudah berawalan "Sewa " dikembalikan
apa adanya; awalan "Jasa " dihapus dulu supaya "Jasa Angkut" menjadi
"Sewa Angkut", bukan "Sewa Jasa Angkut".

"Sewa ..." muncul di: kartu kategori Beranda ("Sewa Rumah Tangga",
"Sewa Cleaning Service", "Sewa Teknisi & Perbaikan", ...), judul daftar
layanan, nama layanan di daftar/detail, detail mitra, ringkasan checkout,
dan daftar pesanan.

## 3. Halaman Phase 5 (baru)

- `lib/features/customer/service_list_page.dart` — daftar layanan per
  kategori (termasuk subkategori, dengan chip filter), route
  `/customer/kategori/:slug`.
- `lib/features/customer/service_detail_page.dart` — detail layanan +
  daftar penawaran mitra (harga mitra), route `/customer/layanan/:id`.
- `lib/features/customer/partner_detail_page.dart` — profil publik mitra
  (view `partner_profiles_public`), route `/customer/mitra/:id`.
- `lib/features/customer/checkout_page.dart` — alamat, jadwal (tanggal +
  jam), catatan, metode pembayaran, lalu `createBooking`, route
  `/customer/checkout/:partnerServiceId`.
- `lib/features/customer/orders_list_page.dart` — daftar pesanan pelanggan
  (tab "Pesanan" di Beranda) + `BookingDetailByIdPage`, route
  `/customer/pesanan` dan `/customer/pesanan/:id`.
- Pendukung: `lib/data/models/service.dart` (Service, PartnerService),
  `lib/data/repositories/service_repository.dart`, `lib/core/money.dart`
  (format Rupiah), `CategoryRepository.bySlug`,
  `BookingRepository.getBookingById`, route di `lib/app/router.dart`.
  Daftar pesanan memakai `myBookingsAsCustomer()` yang sudah ada.

Alur: Beranda -> tap kartu kategori -> daftar layanan -> detail layanan
-> pilih mitra (detail mitra / "Sewa Mitra Ini") -> checkout ->
`BookingRepository.createBooking()` (harga + biaya layanan dibaca ulang
dari server) -> tunai: detail pesanan (belum dibayar); transfer bank:
halaman transfer manual (`ManualTransferPage`, baris payment sudah dibuat
oleh `createBooking`). QRIS/VA/e-wallet ditampilkan nonaktif: butuh Edge
Function `create-payment` yang belum di-deploy. Tunai TIDAK diubah menjadi
PAID (menunggu jawaban Q-a-Q-d pemilik).

Catatan data live (7 Des 2026, dicek via REST dengan anon key): cloud
berisi 21 kategori (11 utama + 10 subkategori), tetapi 0 services,
0 partner_services, dan 0 bookings. Jadi daftar layanan/mitra saat ini
menampilkan state kosong yang jujur ("Belum ada layanan di kategori ini")
sampai mitra menambahkan layanan. Itu bukan bug aplikasi.

## 4. Verifikasi

- `flutter analyze`: 0 error, 0 warning. (36 info: deprecation
  `package:flutter/material.dart` yang sudah ada di seluruh codebase
  sejak Flutter 3.50 — bukan error.)
- Build: `flutter build apk --debug` dengan dart-define SUPABASE_URL +
  SUPABASE_ANON_KEY yang sama seperti sebelumnya (kunci saat ini diambil
dari Management API; kunci yang diekstrak dari APK lama sudah tidak
  berlaku dan ditolak Supabase dengan "Invalid API key").
- APK: `build/app/outputs/flutter-apk/app-debug.apk`, 189.618.194 byte
  (~181 MB), dibangun 7 Des 2026 11:17 UTC.
- Server: `python3 -m http.server 8000` di folder APK, port 8000 Public.
- Unduhan terverifikasi tanpa login: curl ke tautan publik mengembalikan
  HTTP 200, 189.618.194 byte, SHA-256 identik dengan file lokal, dan
  magic byte APK `50 4b 03 04` (PK..).

Tautan unduh:
https://organic-trout-r7vp6766x7gj257x7-8000.app.github.dev/app-debug.apk

## 5. Yang bisa dicoba pemilik di APK baru

1. Beranda: semua kartu kategori tampil penuh tanpa pita merah overflow,
   dengan label "Sewa ..." (mis. "Sewa Rumah Tangga").
2. Tap kartu kategori: masuk daftar layanan kategori itu (saat ini masih
   kosong karena belum ada layanan di cloud — lihat catatan data di atas).
3. Tab "Pesanan": daftar pesanan (saat ini kosong — "Belum ada pesanan").
4. Login lalu kembali ke Beranda: aplikasi memakai konfigurasi Supabase
   yang sama seperti sebelumnya, sehingga data kategori live tampil.

Belum bisa dicoba end-to-end sampai ada layanan + mitra di cloud:
memilih layanan, checkout, dan membuat booking membutuhkan minimal satu
`partner_services` aktif. Itu langkah berikutnya (mitra menambah layanan,
Phase 6), bersama deploy Edge Function dan jawaban Q-a-Q-d.
