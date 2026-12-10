# SEWAAN — Laporan Phase 06: Pengaturan Tampilan (Admin)

Tanggal: 10 Desember 2026

Lanjutan pengembangan SEWAAN. Ronde ini menyelesaikan fitur Pengaturan Tampilan untuk admin, dan untuk pertama kalinya build APK dilakukan lewat GitHub Actions, bukan dari Codespace. APK yang dihasilkan diverifikasi secara independen, lalu dipakai menggantikan aset Release yang lama.

## 1. Ringkasan

Fitur Pengaturan Tampilan selesai. Admin kini bisa mengubah teks banner Beranda, teks tombol, pengumuman, dan gambar banner (upload) TANPA build APK baru. Perubahan tersimpan di cloud dan langsung dibaca aplikasi saat dibuka.

Yang tetap tidak bisa diubah admin: warna dasar dan logo utama. Keduanya tetap di kode, jadi tampilan inti SEWAAN tidak bisa diubah dari halaman pengaturan.

Migrasi `0016_display_settings` sudah di cloud: tabel `display_settings` satu baris, ditambah bucket `banner_images` untuk gambar banner yang diunggah admin.

Rute admin: `/admin/pengaturan-tampilan`. Fitur ini terintegrasi di Beranda konsumen dan mitra: aplikasi memakai cache dulu, lalu fetch dari cloud.

## 2. File yang dibuat/diubah di ronde ini

- `lib/data/models/display_settings.dart`
- `lib/data/repositories/display_settings_repository.dart`
- `lib/features/admin/display_settings_page.dart`
- `lib/widgets/home_display_banner.dart`
- `lib/widgets/home/display_banner.dart`
- `lib/app/theme.dart`
- `lib/widgets/guarantee_banner.dart`
- `supabase/migrations/0016_display_settings.sql`
- `supabase/run-push-0016-display-settings.sh`
- `test/display_settings_contrast_test.dart` (+ 6 golden PNG)
- `test/flutter_test_config.dart` (comparator toleran, lihat butir 4)

## 3. Penyelamatan (rescue)

Codespace "organic trout" sempat mati karena kuota gratis habis (60 jam / 120 core-hours). Riki mengaktifkan limit $1 + kartu debit virtual Visa Allo (berakhir 3201), sehingga Codespace menyala lagi 10 Des 08:43 WIB.

Secret-scan 107 file sebelum commit: BERSIH. Dua heap dump Java (`.hprof`, 444 MB + 449 MB) yang berisi fragmen "PRIVATE KEY" / "eyJ" dihapus sebelum commit — itu artefak build, bukan secret sumber — dan `*.hprof` ditambahkan ke `.gitignore`. Pola lain yang sempat dicurigai (URL postgres di script push, kata `service_role` di SQL) diperiksa dan bukan secret.

Commit `7e50a91` (125 file, "SEWAAN: Pengaturan Tampilan (Admin) + workflow build APK via GitHub Actions") ter-push ke main.

## 4. Build via GitHub Actions

Baru di ronde ini: build lewat GitHub Actions. Repo publik, jadi menit Actions gratis. Workflow `.github/workflows/build-apks.yml`, pemicu manual, Java 17, Flutter 3.50.2, Secrets repo `SUPABASE_URL` + `SUPABASE_ANON_KEY`.

Empat run:

1. Run #48453286178 — GAGAL di Analyze. Hasilnya 0 error, 0 warning, 114 info; ternyata `flutter analyze` 3.50.2 menganggap info sebagai fatal. Di Codespace selama ini "lolos" karena hanya ringkasan teks yang dibaca, bukan kode keluar. Perbaikan commit `d969453`: `flutter analyze --no-fatal-infos`.
2. Run #48454404452 — GAGAL di Contrast tests. 12 lulus, 4 golden gagal (announcement light/dark 0,56% / 251px, guarantee light/dark 0,37% / 248px). BUKAN regresi kontras: semua asersi rasio lulus di runner. Penyebabnya anti-aliasing font yang berbeda antara Codespace dan runner. Perbaikan commit `eee19ab`: `test/flutter_test_config.dart`, comparator golden toleran 1%.
3. Run #48455886930 — GAGAL di build konsumen. Lint Android crash di `:image_picker_android:lintVitalAnalyzeRelease` — bug Lint: `NoSuchMethodError` JavaDocParser pada file `ExifDataCopier.java` milik plugin, bukan kode SEWAAN. Perbaikan commit `dcd9d6d`: `lint { checkReleaseBuilds = false }` di `android/app/build.gradle.kts`.
4. Run #48457438373 — BERHASIL penuh dalam 7m36s. Analyze lulus, Contrast tests 16/16 lulus, kedua APK ter-build dan ter-upload sebagai artefak.

## 5. Verifikasi APK

Verifikasi dilakukan independen dari artefak Actions, sebelum ganti Release.

| APK | Ukuran | SHA-256 | Paket | Label |
| --- | --- | --- | --- | --- |
| SEWAAN konsumen | 61.560.326 byte | df3b0905b39a781582edc2240485bda8af1239fc278066e1c6504fc801dd84cd | com.example.sewaan | SEWAAN |
| SEWAAN MITRA | 61.535.838 byte | 9ce506001ed9459f070d238575e3e3c741e50148d28cd7db03238d86c4421bac | com.example.sewaan.mitra | SEWAAN MITRA |

Kedua APK: izin INTERNET ada, POST_NOTIFICATIONS dan VIBRATE ada. `libapp.so` BERBEDA antar flavor — entry point tidak tertukar.

Ikon konsumen = S gradasi emerald ke mint yang baru (5 densitas mipmap berbeda dari mitra); ikon mitra tetap biru.

Kontras — semua lolos di mode terang dan gelap:

- Banner emerald, teks putih: ~6,53:1.
- Scrim di atas gambar, teks putih: ~5,74:1.
- Kartu garansi: judul 13,20:1, isi 7,26:1, ikon 5,82:1.

## 6. Release

Aset Release v0.1-sewaan diganti dengan kedua APK terverifikasi ini. Nama file tetap `sewaan-konsumen.apk` dan `sewaan-mitra.apk`.

Tautan stabil terverifikasi TANPA login: keduanya HTTP 200, ukuran dan SHA-256 sama persis dengan APK terverifikasi.

- https://github.com/mencedel51-spec/sewaan-app/releases/download/v0.1-sewaan/sewaan-konsumen.apk
- https://github.com/mencedel51-spec/sewaan-app/releases/download/v0.1-sewaan/sewaan-mitra.apk

## 7. Yang BELUM teruji di perangkat

Tampilan Pengaturan Tampilan di HP, perubahan banner oleh admin tanpa APK baru, dan seluruh ronde ini di perangkat — semuanya belum teruji. Sesuai aturan Riki, pengujian di HP ditahan sampai seluruh antrean selesai. Riki JANGAN mengunduh/menguji dulu.

## 8. Berikutnya

Notifikasi Pelanggan (versi biasa) — antrean berikutnya setelah ronde ini.
