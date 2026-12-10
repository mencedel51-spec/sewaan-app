# SEWAAN — Laporan Phase 08: Alamat Tersimpan

Tanggal: 10 Desember 2026

## 1. Ringkasan

Pelanggan kini menyimpan alamat rumah beserta pin-nya SEKALI di Profil, pada menu "Alamat Tersimpan". Saat checkout, pelanggan tinggal MEMILIH alamat yang sudah tersimpan — tidak perlu mengisi ulang alamat dan menandai pin di peta pada setiap pesanan. Bila ada alamat utama, alamat itu terpilih otomatis saat checkout dibuka. Tujuannya sederhana: mengurangi salah alamat, karena alamat yang sudah benar cukup dipilih ulang, bukan diketik ulang.

## 2. Keputusan skema: pakai ulang tabel `addresses`

Tidak ada tabel baru di ronde ini. Tabel `public.addresses` yang sudah ada sejak migrasi `0001` sudah menyimpan label, teks alamat, `lat`/`lng`, dan `is_default` per pemilik, dengan RLS pemilik di migrasi `0002`; `bookings` pun sudah merujuk alamat lewat `address_id`. Satu-satunya yang kurang adalah patokan, jadi migrasi BARU `0017` (`supabase/migrations/0017_saved_address_landmark.sql`) hanya menambah satu kolom: `addresses.landmark text` (nullable).

Script push `supabase/run-push-0017-saved-address-landmark.sh` dibuat mengikuti pola script lama (prompt kata sandi tersembunyi + `supabase db push --yes`) dan BELUM dijalankan — push migrasi hanya Riki yang bisa menjalankan.

## 3. File yang dibuat/diubah

9 file, 947 insersi.

- `lib/data/models/saved_address.dart` (baru — model + logika pemilihan murni)
- `lib/data/repositories/address_repository.dart` (baru — semua query dibatasi satu `user_id`; RLS `0002` lapisan kedua)
- `lib/features/customer/saved_addresses_page.dart` (baru — daftar, tambah, ubah, hapus, jadikan alamat utama; form memakai ulang pemilih lokasi OpenStreetMap/`flutter_map` `ServiceLocationPicker` untuk pin, plus label, teks alamat, dan patokan opsional)
- `lib/features/customer/checkout_page.dart` (diubah — alamat tersimpan tampil sebagai pilihan di atas field alamat; memilih mengisi alamat + patokan + pin dan menautkan booking lewat `address_id`; "Alamat baru" membatalkan pilihan; mengedit teks alamat manual membatalkan pilihan tersimpan)
- `lib/features/customer/customer_profile_page.dart` (diubah — entri baru "Alamat Tersimpan")
- `lib/data/repositories/booking_repository.dart` (diubah — `addressId` opsional disimpan sebagai `bookings.address_id`)
- `test/saved_address_test.dart` (baru — 10 test)
- `supabase/migrations/0017_saved_address_landmark.sql` (baru)
- `supabase/run-push-0017-saved-address-landmark.sh` (baru)

## 4. Privasi

Alamat hanya terlihat pemiliknya: repository membatasi semua query ke `user_id` pemilik, dan RLS menjadi lapisan kedua. Catatan jujur: kebijakan RLS lama di `0002` juga mengizinkan admin membaca alamat saat menangani pengaduan — kebijakan itu TIDAK diubah dalam ronde ini.

## 5. Test + analyze

`flutter test`: 40/40 lulus (10 alamat tersimpan baru + 14 notifikasi pelanggan + 10 kontras pengaturan tampilan + 6 kontras garansi).

`flutter analyze --no-fatal-infos`: 0 error, 0 warning (119 info, semuanya info gaya/deprecation yang sudah ada sejak lama di repo).

Secret-scan 9 file yang diubah bersih (hanya false positive `super.key` dan prompt kata sandi di script push yang tidak menyimpan kata sandi).

Commit `dd5ae35` ("SEWAAN: Alamat Tersimpan") ter-push ke `main`.

## 6. Catatan pelaksanaan

Di Codespace, Flutter tidak ada di PATH (dipakai lewat `/home/codespace/flutter/bin/flutter`); satu kali jalan test penuh sempat macet ~10 menit saat memuat test kontras karena dua proses test berjalan bersamaan di memori yang sempit — jalan ulang sendirian lulus 40/40, dan CI Actions tetap menjadi gerbang verifikasi.

## 7. Build + verifikasi APK

Run Actions #48485488301 BERHASIL penuh dalam 7m19s: Analyze lulus, Tests lulus, dan kedua APK ter-build dan ter-upload sebagai artefak.

Verifikasi dilakukan independen dari artefak Actions, sebelum ganti Release.

| APK | Ukuran (byte) | SHA-256 | Paket | Label |
| --- | --- | --- | --- | --- |
| SEWAAN konsumen | 61.904.426 | `03699993e6e9a2f4875e60811108315f223fd6726083ecd73ad2293ddb885425` | `com.example.sewaan` | SEWAAN |
| SEWAAN MITRA | 61.879.938 | `4dce8fcfffded12ef66da3815d3e7a8075e223b30cebaa818829bdbbeceac86f` | `com.example.sewaan.mitra` | SEWAAN MITRA |

Catatan: `libapp.so` keduanya berbeda dari Phase 07 dan antar flavor — kode baru terbukti masuk, entry point tidak tertukar. Kedua APK: izin `INTERNET` ada. Ikon konsumen S gradasi baru, mitra tetap biru (5 densitas mipmap berbeda).

## 8. Release

Aset Release `v0.1-sewaan` diganti dengan kedua APK terverifikasi ini (nama file tetap `sewaan-konsumen.apk` dan `sewaan-mitra.apk`).

Tautan stabil terverifikasi TANPA login: keduanya HTTP 200, ukuran dan SHA-256 sama persis dengan APK terverifikasi.

- https://github.com/mencedel51-spec/sewaan-app/releases/download/v0.1-sewaan/sewaan-konsumen.apk
- https://github.com/mencedel51-spec/sewaan-app/releases/download/v0.1-sewaan/sewaan-mitra.apk

## 9. PERHATIAN — migrasi 0017 BELUM masuk cloud

Fitur menyimpan patokan akan gagal sampai Riki menjalankan `./supabase/run-push-0017-saved-address-landmark.sh` dengan kata sandi DB (satu langkah, sama seperti push migrasi sebelumnya). Fitur lain (alamat + pin) tidak bergantung pada kolom baru ini.

## 10. Yang BELUM teruji di perangkat

Alamat Tersimpan di HP — sesuai aturan Riki, pengujian di HP ditahan sampai seluruh antrean selesai; Riki JANGAN mengunduh/menguji dulu.

## 11. Berikutnya

Jadwal Hari Ini (mitra).
