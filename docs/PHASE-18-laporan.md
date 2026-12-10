# PHASE-18 — Notifikasi keras mitra persisten (SEWAAN)

## Summary

- Temuan uji Riki 11 Des 00:49 WIB: notifikasi keras mitra ADA di
  kode (suara, getar, Importance.max, channel `sewaan_new_order`)
  dan polling 30 detik ADA — tapi seed saat halaman Beranda mitra
  dibuka menelan semua pesanan pending yang sudah ada. Pesanan yang
  masuk saat aplikasi tutup tidak pernah memicu notifikasi keras.
- Perbaikan: ID pesanan yang sudah dinotifikasi kini dicatat
  PERSISTEN di SharedPreferences (bukan hanya di memori). Tiap
  polling — TERMASUK polling pertama saat halaman dibuka — pesanan
  pending yang ID-nya belum pernah dinotifikasi memicu notifikasi
  keras SEKALI, lalu dicatat. Satu pesanan tidak pernah
  dinotifikasi dua kali.
- Polling pertama tetap langsung saat halaman dibuka; daftar yang
  sudah dinotifikasi dimuat SEBELUM polling pertama, supaya pesanan
  pending lama tidak dibunyikan ulang. Daftar dipangkas ke 200 ID
  terakhir supaya tidak tumbuh tanpa batas.
- APK ini juga membawa perbaikan teks error jujur 42501 dari commit
  `11fdcd8` ("Izin database belum diberikan (42501)...") yang belum
  masuk APK Phase 17.

## Files changed

- `lib/core/partner_notified_orders.dart` (baru):
  `PartnerNotifiedOrderStore` (load/save SharedPreferences, key
  `sewaan_notified_order_ids`, max 200), `freshPendingIds`
  (pending - sudah-dinotifikasi), `mergeNotifiedIds` (gabung tanpa
  duplikat, pangkas ke yang terakhir).
- `lib/features/partner/partner_home_page.dart`: `_startPolling`
  kini async — memuat daftar persisten dulu, lalu timer 30 detik +
  polling pertama langsung. `_pollNewOrders` membunyikan hanya ID
  segar, mencatat persisten SEBELUM refresh UI, dan menolak
  polling untuk partnerId yang sudah tidak aktif. Variabel
  `_knownPendingIds`/`_pollSeeded` (memori saja) dihapus.
- `test/partner_notified_orders_test.dart` (baru) — 10 test:
  logika himpunan segar, gabung + pangkas, dan round-trip
  SharedPreferences (mock).
- `docs/PHASE-18-laporan.md` (baru) — laporan ini.
- Commit kode: `3735d44`. Commit laporan: lihat "Release".

## Build + APK verification

- `flutter test`: 124/124 lulus (10 test baru).
- `flutter analyze --no-fatal-infos`: 0 error, 0 warning (139 info).
- Secret-scan pada diff: bersih.
- GitHub Actions run #48614178638 untuk commit `3735d44`:
  SUCCEEDED dalam 6m54s (Analyze lulus, Tests lulus, keystore
  lulus, kedua APK dibangun dan diunggah). Catatan: pemantauan
  pertama putus di tengah jalan karena galat aliran API GitHub
  (`stream error ... received from peer`) — bukan kegagalan build;
  pemantauan ulang memastikan run selesai lulus, dan kesimpulan
  run diperiksa ulang dengan `gh run view` sebelum melapor.
- Verifikasi independen dari artifact Actions, sebelum
  mengganti Release:

| APK | Size | SHA-256 | Package | Label |
| --- | ---: | --- | --- | --- |
| SEWAAN (consumer) | 62,703,586 | 56f611175be360815d3648d4b2733a03ca3973fc801984acf690a7423c7106eb | com.example.sewaan | SEWAAN |
| SEWAAN MITRA (partner) | 62,662,714 | 9158ad513feae5d961b17f5aca48f7e0e319c0cab93a54d6eac6ccca2d17e381 | com.example.sewaan.mitra | SEWAAN MITRA |

- Ukuran mitra sama persis dengan Phase 17 (62.662.714), tetapi
  SHA-256 berbeda dan `libapp.so` berbeda, jadi kode baru masuk.
- `libapp.so` BERBEDA dari Phase 17 di kedua flavor
  (konsumen `118fa38b…` vs `5651edbd…`, mitra `3947abdf…` vs
  `8ffc253c…`), jadi kode baru masuk ke kedua APK. Kedua
  `libapp.so` juga berbeda satu sama lain — entry point tidak
  tertukar.
- Kedua APK punya izin INTERNET, POST_NOTIFICATIONS, VIBRATE.
- Sidik jari sertifikat tanda tangan KEDUA APK SAMA:
  `5A:D9:35:68:6D:68:6D:1D:C1:DF:BB:43:3E:D9:19:11:F6:84:83:FD:63:AA:68:CD:B4:3D:C6:FD:6D:02:6B:11`
  (subject/issuer `C=ID, O=SEWAAN, OU=SEWAAN, CN=SEWAAN`) —
  sama dengan keystore tetap. Update dari APK Phase 17 bisa
  langsung menimpa tanpa uninstall.

## Release

- Aset Release `v0.1-sewaan` diganti dengan kedua APK
  terverifikasi ini (nama file tidak berubah).
- Tautan stabil terverifikasi TANPA login: keduanya HTTP 200,
  ukuran + SHA-256 sama persis dengan APK terverifikasi.
  - https://github.com/mencedel51-spec/sewaan-app/releases/download/v0.1-sewaan/sewaan-konsumen.apk
  - https://github.com/mencedel51-spec/sewaan-app/releases/download/v0.1-sewaan/sewaan-mitra.apk

## Keterbatasan yang masih diketahui

- Perilaku notifikasi diverifikasi lewat test unit (logika
  himpunan + simpan/muat persisten) dan pemeriksaan alur
  seed/polling di kode — BUKAN lewat uji live di perangkat.
  Uji live yang masih menunggu Riki: buat pesanan baru saat
  aplikasi mitra tertutup (bukan dimatikan total), buka aplikasi
  mitra — pesanan harus dibunyikan keras sekali; buka lagi —
  tidak dibunyikan ulang.
- Batasan jujur: bila aplikasi mitra dimatikan TOTAL, tanpa FCM
  tidak ada yang bisa membangunkannya. Perbaikan ini hanya
  menjangkau aplikasi yang sedang berjalan (foreground/
  background) dan yang dibuka setelah pesanan masuk. SEWAAN
  tetap Rp0 dan tidak memakai FCM.

## Next

- Antrean lama, satu ronde sekali: ETA → Pengingat Penilaian →
  Foto Depan Rumah → Info Pelanggan untuk Mitra → Urutkan Mitra →
  Radius Layanan → Tombol Darurat Mitra.
