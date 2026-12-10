# PHASE-13 — Hapus Banner Hero Beranda Konsumen (SEWAAN)

## Summary

- Kotak hero hijau tua di Beranda konsumen — berisi tagline "Satu
  aplikasi, semua kebutuhan." dan tombol "Ayu jiihh.., sewa
  sekarang!" — sudah dihapus. Isi menu di bawahnya (kartu garansi
  7 hari, pencarian, tombol Pengaduan/Bantuan, kartu kategori)
  naik ke atas.
- Yang tetap: header SEWAAN, kartu garansi 7 hari, pencarian,
  tombol Pengaduan dan Bantuan, kartu kategori, dan bilah
  pengumuman bila admin mengaturnya.
- Modul Pengaturan Tampilan di Admin Dashboard tetap ada dan
  tidak dihapus; pengaturan pengumumannya masih berfungsi.
  Pengaturan teks/tombol banner di modul itu tidak lagi
  berpengaruh ke Beranda konsumen (tidak ada lagi banner yang
  menampilkannya), sesuai perintah Riki.

## Files changed

- `lib/features/customer/customer_home_page.dart` — satu-satunya
  file yang berubah: blok `Padding` berisi `HomeDisplayBanner`
  dihapus dari `Column` Beranda, diganti komentar yang
  menjelaskan penghapusan dan perintahnya. Import
  `home_display_banner.dart` tetap dipertahankan karena
  `AnnouncementBar` (pengumuman admin) didefinisikan di file
  yang sama dan masih dipakai di halaman ini.
- Widget `HomeDisplayBanner` sendiri TIDAK dihapus: masih
  dipakai di pratinjau Pengaturan Tampilan admin
  (`display_settings_page.dart`) dan test kontrasnya masih
  berlaku. Beranda mitra (`partner_home_page.dart`) juga
  tidak disentuh — perintah ini hanya untuk Beranda konsumen.
- `docs/PHASE-13-laporan.md` (baru) — laporan ini.
- Commit kode: `e0cef85`. Commit laporan: lihat "Release" di
  bawah.

## Build + APK verification

- `flutter test`: 71/71 lulus (tidak ada test baru di ronde
  ini; test kontras banner 10/10 tetap lulus karena widgetnya
  tidak dihapus).
- `flutter analyze --no-fatal-infos`: 0 error, 0 warning
  (123 info — sama dengan baseline).
- Secret-scan pada diff: bersih.
- GitHub Actions run #48560572501 SUCCEEDED dalam 7m10s untuk
  commit `e0cef85`: Analyze lulus, Tests lulus, "Restore
  release keystore" lulus, kedua APK dibangun dan diunggah.
- Verifikasi independen dari artifact Actions, sebelum
  mengganti Release:

| APK | Size | SHA-256 | Package | Label |
| --- | ---: | --- | --- | --- |
| SEWAAN (consumer) | 62,003,006 | 9d0c9328078ed98ac9c82e6fdb12b394948c4806dec8646ec69a9a925967f239 | com.example.sewaan | SEWAAN |
| SEWAAN MITRA (partner) | 61,962,134 | 84b5b9272c906cdd5c873b954dc77e38965b106260b08289675c41b78b75ac54 | com.example.sewaan.mitra | SEWAAN MITRA |

- Catatan jujur soal ukuran: ukuran kedua APK sama persis
  dengan Phase 12 (62.003.006 / 61.962.134 byte) — kebetulan
  karena perubahannya kecil (satu pemakaian widget dihapus,
  kode widgetnya tetap ada di aplikasi). SHA-256 berbeda dan
  `libapp.so` BERBEDA dari Phase 12 di kedua flavor
  (konsumen `26e3e397…` vs `6f2ac042…`, mitra `8d3966a2…` vs
  `3d6106c3…`), jadi binary-nya terbukti berubah dan kode
  baru masuk ke kedua APK. Kedua `libapp.so` juga berbeda
  satu sama lain — entry point tidak tertukar.
- Kedua APK punya izin INTERNET, POST_NOTIFICATIONS, VIBRATE.
- Sidik jari sertifikat tanda tangan KEDUA APK SAMA:
  `5A:D9:35:68:6D:68:6D:1D:C1:DF:BB:43:3E:D9:19:11:F6:84:83:FD:63:AA:68:CD:B4:3D:C6:FD:6D:02:6B:11`
  (subject/issuer `C=ID, O=SEWAAN, OU=SEWAAN, CN=SEWAAN`) —
  sama dengan keystore tetap. Update dari APK Phase 12 bisa
  langsung menimpa tanpa uninstall.

## Release

- Aset Release `v0.1-sewaan` diganti dengan kedua APK
  terverifikasi ini (nama file tidak berubah).
- Tautan stabil terverifikasi TANPA login: keduanya HTTP 200,
  ukuran + SHA-256 sama persis dengan APK terverifikasi.
  - https://github.com/mencedel51-spec/sewaan-app/releases/download/v0.1-sewaan/sewaan-konsumen.apk
  - https://github.com/mencedel51-spec/sewaan-app/releases/download/v0.1-sewaan/sewaan-mitra.apk

## Keterbatasan yang masih diketahui

- Beranda tanpa banner belum dilihat di perangkat (tidak ada
  pengujian perangkat di ronde ini); verifikasi adalah test
  unit + analyze + build Actions + verifikasi APK. Tampilan
  Beranda baru pertama kali terlihat saat Riki membuka build
  ini di HP.
- Tiga migrasi 0017/0018/0019 masih belum di-push ke cloud
  (lihat laporan Phase 12 untuk perintah push-nya).

## Next

- QRIS (Tunai + QRIS Shopee), lalu pin lokasi di checkout,
  lalu KONTRAKAN.
