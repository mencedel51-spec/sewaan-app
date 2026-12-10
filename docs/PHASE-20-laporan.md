# PHASE-20 — Pengingat penilaian sekali saja (SEWAAN)

## Summary

- Antrean lama item 2: bila pelanggan belum memberi penilaian SATU
  HARI setelah pesanan selesai, kirim SATU pengingat yang lembut —
  tidak lebih.
- Pengingat = dua hal sekaligus, sekali per pesanan:
  1. Notifikasi lokal di kanal biasa ("Boleh minta
     penilaiannya?" — tanpa bunyi/getar keras).
  2. Kartu di atas daftar Pesanan Saya: "Boleh minta
     penilaiannya? Pesanan SWN-... sudah selesai. Penilaianmu
     membantu mitra dipercaya warga Sewan." + tombol "Beri
     Penilaian" (buka halaman ulasan) dan "Nanti" (tutup kartu).
- Sekali saja, dijamin: pengingat ditandai terkirim di
  SharedPreferences SEBELUM ditampilkan — jadi walau aplikasi
  tertutup saat itu juga, pengingat itu tidak akan pernah muncul
  lagi, meskipun pelanggan menutup kartu tanpa menilai. Bila
  pelanggan sudah menilai, tidak ada pengingat sama sekali.
- Waktu selesai diambil dari `bookings.completed_at` (diisi
  `transition_booking` saat status menjadi completed, migrasi
  0003) — BUKAN `updated_at`, supaya perubahan baris lain tidak
  menggeser pengingat. Bila `completed_at` null (pesanan lama),
  tidak ada pengingat — jangan menebak waktu selesai.
- Bila ada beberapa pesanan yang waktunya diingatkan, yang
  diingatkan hanya SATU per kunjungan halaman Pesanan Saya: yang
  paling lama selesai. Sisanya menunggu kunjungan berikutnya —
  masing-masing tetap sekali saja.

## Files changed

- `lib/data/models/booking.dart`: field baru `completedAt`
  (nullable, dari `bookings.completed_at`). Tidak ada perubahan
  skema — kolom ini sudah ada di database sejak migrasi 0003,
  hanya belum dibaca model.
- `lib/features/review/rating_reminder.dart` (baru): logika murni
  `ratingReminderDue` (selesai >= 24 jam, belum dinilai, belum
  pernah diingatkan), teks pengingat, dan `RatingReminderStore`
  (daftar ID terkirim di SharedPreferences, maks 200 — pola yang
  sama dengan PartnerNotifiedOrderStore Phase 18).
- `lib/core/customer_order_notifier.dart`: `showRatingReminder`
  — notifikasi lembut di kanal `sewaan_order_updates` yang sudah
  ada (tanpa bunyi/getar keras).
- `lib/features/customer/orders_list_page.dart`: `_maybeRemind`
  (cek kandidat saat halaman dimuat + saat refresh; tanya
  `myReviewForBooking` per kandidat; tandai terkirim dulu baru
  tampilkan) dan kartu `_RatingReminderCard` di atas daftar.
- `test/rating_reminder_test.dart` (baru) — 10 test: batas
  24 jam (23 jam belum due, 24 jam due), sudah dinilai,
  sudah diingatkan, completedAt null, teks, dan round-trip
  store (termasuk idempotent markSent).
- `docs/PHASE-20-laporan.md` (baru) — laporan ini.
- Commit kode: `2ebd15a`. Commit laporan: lihat "Release".
- TIDAK ADA migrasi baru di ronde ini.

## Build + APK verification

- `flutter test`: 141/141 lulus (10 test pengingat baru).
- `flutter analyze --no-fatal-infos`: 0 error, 0 warning (139 info).
- Secret-scan pada diff: bersih.
- GitHub Actions run #48619284311 untuk commit `2ebd15a`:
  SUCCEEDED dalam 9m55s (Analyze lulus, Tests lulus, keystore
  lulus, kedua APK dibangun dan diunggah).
- Verifikasi independen dari artifact Actions, sebelum
  mengganti Release:

| APK | Size | SHA-256 | Package | Label |
| --- | ---: | --- | --- | --- |
| SEWAAN (consumer) | 62,703,630 | 272ba1c38ae12ad30dad5b65bb8dccbd98a80e0ec4e76655049c6f76c0c2dccd | com.example.sewaan | SEWAAN |
| SEWAAN MITRA (partner) | 62,662,758 | b48502e0314e65b2f33072dc0c693af26d06235a4ce896ade8992bf1ab77d7a8 | com.example.sewaan.mitra | SEWAAN MITRA |

- `libapp.so` BERBEDA dari Phase 19 di kedua flavor
  (konsumen `fbaf916a…` vs `cdefead5…`, mitra `76eef1e9…` vs
  `0a60e2fd…`), jadi kode baru masuk ke kedua APK. Kedua
  `libapp.so` juga berbeda satu sama lain — entry point tidak
  tertukar.
- Kedua APK punya izin INTERNET, POST_NOTIFICATIONS, VIBRATE.
- Sidik jari sertifikat tanda tangan KEDUA APK SAMA:
  `5A:D9:35:68:6D:68:6D:1D:C1:DF:BB:43:3E:D9:19:11:F6:84:83:FD:63:AA:68:CD:B4:3D:C6:FD:6D:02:6B:11`
  (subject/issuer `C=ID, O=SEWAAN, OU=SEWAAN, CN=SEWAAN`) —
  sama dengan keystore tetap. Update dari APK Phase 19 bisa
  langsung menimpa tanpa uninstall.

## Release

- Aset Release `v0.1-sewaan` diganti dengan kedua APK
  terverifikasi ini (nama file tidak berubah).
- Tautan stabil terverifikasi TANPA login: keduanya HTTP 200,
  ukuran + SHA-256 sama persis dengan APK terverifikasi.
  - https://github.com/mencedel51-spec/sewaan-app/releases/download/v0.1-sewaan/sewaan-konsumen.apk
  - https://github.com/mencedel51-spec/sewaan-app/releases/download/v0.1-sewaan/sewaan-mitra.apk

## Keterbatasan yang masih diketahui

- Pengingat diverifikasi lewat test unit (batas 24 jam, sekali
  saja, store) dan pemeriksaan kode — BUKAN lewat uji live di
  perangkat. Uji live yang masih menunggu Riki: pesanan selesai
  > 24 jam yang belum dinilai (mis. pesanan lama yang sengaja
  tidak dinilai) — saat membuka Pesanan Saya harus muncul satu
  notifikasi + satu kartu; buka lagi — tidak muncul lagi.
- Pengingat hanya jalan saat aplikasi pelanggan dibuka dan
  halaman Pesanan Saya dimuat. Tanpa FCM, aplikasi yang
  dimatikan total tidak bisa dibangunkan untuk mengingatkan.
- Pesanan `SWN-20261209-0003` (selesai 9 Des, sudah dinilai 5)
  tidak akan pernah diingatkan — benar, karena sudah dinilai.

## Next

- Antrean lama, satu ronde sekali: Foto Depan Rumah → Info
  Pelanggan untuk Mitra → Urutkan Mitra → Radius Layanan →
  Tombol Darurat Mitra.
