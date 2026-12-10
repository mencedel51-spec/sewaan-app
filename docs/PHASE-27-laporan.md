# PHASE-27 — Detail pesanan pelanggan bisa digulir, tombol Batalkan tercapai (SEWAAN)

## Summary

- Temuan uji live Riki (11 Des 03:30 WIB): tombol "Batalkan
  Pesanan" di halaman detail pesanan pelanggan TIDAK BISA
  dicapai — terpotong di tepi bawah layar dan halaman tidak bisa
  digulir ("sudah mentok").
- Penyebab: `lib/features/booking/booking_detail_page.dart`
  memakai `Column` biasa TANPA `SingleChildScrollView`; tombol
  Batalkan diletakkan setelah `Spacer()` di ujung bawah. Di HP
  layar kecil, isi halaman lebih tinggi dari viewport, jadi tombol
  terdorong keluar layar — dan karena halaman tidak bisa digulir,
  tombol itu tidak bisa dicapai sama sekali. Verifikasi: tidak ada
  tombol Batal lain di alur pelanggan — pelanggan saat ini TIDAK
  BISA membatalkan pesanan pending/accepted.

## Perbaikan

- Halaman detail pesanan kini `SingleChildScrollView` dengan
  padding bawah 28 (ruang napas di bawah tombol).
- `Spacer()` diganti jarak tetap 24 (Spacer tidak valid di dalam
  scroll view tak berbatas).
- Tombol "Batalkan Pesanan" tetap di ujung konten (pending /
  accepted) — sekarang bisa digulir sampai bawah dan diketuk.
- Audit halaman lain yang memakai pola sama (Phase 28 handoff):
  - Detail pesanan MITRA (`partner_booking_detail_page.dart`)
    SUDAH memakai `SingleChildScrollView` — tidak terdampak.
  - Satu-satunya `Spacer()` lain ada di halaman approval admin
    (`partner_approval_page.dart:207`) — tetapi di dalam `Row`
    (pemakaian yang benar dan berbatas), bukan di Column tanpa
    scroll — tidak terdampak.
  - Jadi hanya halaman ini yang diperbaiki.

## Files changed

- `lib/features/booking/booking_detail_page.dart`: Column ->
  SingleChildScrollView + padding bawah 28; Spacer -> SizedBox 24.
- `test/booking_detail_scroll_test.dart` (baru) — 2 widget test:
  viewport kecil 360x640 (HP 720p): tombol Batalkan bisa digulir
  sampai terlihat penuh + hittable; halaman memakai
  SingleChildScrollView. Test memompa halaman asli (Supabase
  dummy + mock SharedPreferences, seperti pola Phase 27 — tanpa
  mengetuk tombol, supaya tidak memanggil repository asli).
- `docs/PHASE-27-laporan.md` (baru) — laporan ini.
- Commit kode: `0df4498`. Commit laporan: lihat "Release".

## Build + APK verification

- `flutter test`: 187/187 lulus (2 test baru).
- `flutter analyze --no-fatal-infos`: 0 error, 0 warning (149 info).
- Secret-scan pada diff: bersih.
- GitHub Actions run #48642797518 untuk commit `9baadae`
  (kode 27 + laporan 26): SUCCEEDED dalam 7m29s (Analyze
  lulus, Tests lulus, keystore lulus, kedua APK dibangun dan
  diunggah).
- Verifikasi independen dari artifact Actions, sebelum
  mengganti Release:

| APK | Size | SHA-256 | Package | Label |
| --- | ---: | --- | --- | --- |
| SEWAAN (consumer) | 62,834,946 | caabec4ad7192e4be5c8b8d0f92f25bdc81e75b2868e2807c611ff4d4a0740dc | com.example.sewaan | SEWAAN |
| SEWAAN MITRA (partner) | 62,876,002 | 040a511065683121ac79c54b9fe936579971e4e76f1a37ec2699b445fc0affc4 | com.example.sewaan.mitra | SEWAAN MITRA |

- Ukuran APK SAMA dengan Phase 26 (perubahan ini hanya tata
  letak, bukan aset baru) — SHA-256 tetap berbeda karena kode
  berubah.
- `libapp.so` BERBEDA dari Phase 26 di kedua flavor
  (konsumen `bd5c550a…` vs `d40ba426…`, mitra `cb8f9706…` vs
  `2c3922f3…`). Kedua `libapp.so` juga berbeda satu sama lain —
  entry point tidak tertukar.
- Kedua APK punya izin INTERNET, POST_NOTIFICATIONS, VIBRATE,
  dan ACCESS_NOTIFICATION_POLICY (Phase 26).
- Sidik jari sertifikat tanda tangan KEDUA APK SAMA:
  `5A:D9:35:68:6D:68:6D:1D:C1:DF:BB:43:3E:D9:19:11:F6:84:83:FD:63:AA:68:CD:B4:3D:C6:FD:6D:02:6B:11`
  (subject/issuer `C=ID, O=SEWAAN, OU=SEWAAN, CN=SEWAAN`) —
  sama dengan keystore tetap. Update dari APK Phase 26 bisa
  langsung menimpa tanpa uninstall.
- Catatan verifikasi: unduhan tautan stabil sempat gagal dua
  kali (curl error 23) karena /tmp penuh (tmpfs 512 MB, sisa
  unduhan ronde sebelumnya). Setelah membersihkan /tmp, kedua
  tautan diunduh ulang dan SHA-256 cocok persis. Pelajaran:
  bersihkan /tmp di awal setiap ronde verifikasi.

## Release

- Aset Release `v0.1-sewaan` diganti dengan kedua APK
  terverifikasi ini (nama file tidak berubah).
- Tautan stabil terverifikasi TANPA login: keduanya HTTP 200,
  ukuran + SHA-256 sama persis dengan APK terverifikasi.
  - https://github.com/mencedel51-spec/sewaan-app/releases/download/v0.1-sewaan/sewaan-konsumen.apk
  - https://github.com/mencedel51-spec/sewaan-app/releases/download/v0.1-sewaan/sewaan-mitra.apk

## Keterbatasan yang masih diketahui

- Perbaikan diverifikasi lewat widget test (viewport kecil) +
  verifikasi APK — BUKAN lewat uji live di perangkat. Uji live
  yang masih menunggu Riki (dengan APK ini): buka detail
  pesanan pending di HP → gulir sampai bawah → tombol
  "Batalkan Pesanan" harus terlihat penuh dan bisa diketuk →
  pesanan menjadi 'Dibatalkan'.

## Next

- Phase 28 (sudah dikode): notifikasi penolakan pembayaran
  admin benar-benar sampai + alasan wajib + tanpa duplikat.
  Build 28 dipicu setelah laporan ini.
- Sesudah itu antrean lama: Info Pelanggan untuk Mitra →
  Urutkan Mitra → Radius Layanan → Tombol Darurat Mitra.
