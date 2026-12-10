# PHASE-19 — ETA mitra di layar tracking (SEWAAN)

## Summary

- Antrean lama item 1: layar tracking menampilkan perkiraan waktu
  kedatangan mitra, dihitung dari JARAK.
- Tampilan baru: di bawah peta lacak mitra (detail pesanan
  pelanggan), muncul baris tebal "Mitra sampai sekitar X menit
  lagi" — mis. "Mitra sampai sekitar 7 menit lagi".
- Perhitungan: jarak garis lurus (Haversine) dari lokasi live
  mitra ke pin rumah pelanggan, dibagi kecepatan asumsi 25 km/jam
  (motor di jalan kampung), dibulatkan ke atas, minimal 1 menit.
  1 km -> 3 menit, 5 km -> 12 menit.
- ETA hanya tampil bila ketiganya ada: status accepted/on_the_way
  (mitra sedang menuju rumah), pin rumah pelanggan ada
  (bookings.latitude/longitude, migrasi 0021), DAN lokasi live
  mitra ada. Bila salah satu tidak ada, ETA disembunyikan — jangan
  tampilkan angka yang salah.
- `in_progress` berarti mitra SUDAH sampai (sedang bekerja): ETA
  disembunyikan.
- Jujur soal angka: ini PERKIRAAN, bukan janji. Jarak garis lurus
  selalu lebih pendek dari jarak jalan sebenarnya, dan kecepatan
  25 km/jam adalah asumsi rata-rata, bukan kecepatan mitra yang
  sebenarnya.

## Files changed

- `lib/features/booking/booking_location.dart`: logika murni ETA
  — `etaAverageSpeedKmh` (25.0), `etaMinutesFromKm` (ceil, min 1),
  `etaLabel`, `showEtaForStatus` (hanya accepted + on_the_way).
- `lib/features/maps/live_tracking_section.dart`: parameter baru
  `homeLatitude`/`homeLongitude` (opsional, null = ETA
  disembunyikan); `_etaText` menghitung label dari lokasi live +
  pin rumah; label tampil tebal di bawah peta, di atas baris
  "Terakhir diperbarui".
- `lib/features/booking/booking_detail_page.dart`: meneruskan
  `_booking.latitude`/`_booking.longitude` ke LiveTrackingSection.
- `test/booking_location_test.dart`: 7 test ETA baru
  (pembulatan menit, format label, status yang relevan).
- `docs/PHASE-19-laporan.md` (baru) — laporan ini.
- Commit kode: `f035697`. Commit laporan: lihat "Release".
- Tidak ada migrasi baru di ronde ini (pin rumah sudah ada sejak
  migrasi 0021; lokasi live sudah ada sejak migrasi 0010).

## Build + APK verification

- `flutter test`: 131/131 lulus (7 test ETA baru).
- `flutter analyze --no-fatal-infos`: 0 error, 0 warning (139 info).
- Secret-scan pada diff: bersih.
- GitHub Actions run #48616514897 untuk commit `f035697`:
  SUCCEEDED dalam 7m1s (Analyze lulus, Tests lulus, keystore
  lulus, kedua APK dibangun dan diunggah).
- Verifikasi independen dari artifact Actions, sebelum
  mengganti Release:

| APK | Size | SHA-256 | Package | Label |
| --- | ---: | --- | --- | --- |
| SEWAAN (consumer) | 62,703,586 | e8144776498e00aa750ce100fd2078259c0809d2f99edeeb1c359f3957a2be91 | com.example.sewaan | SEWAAN |
| SEWAAN MITRA (partner) | 62,662,714 | d56543298643d7d87ce532c9c75cc03fb6cb3bc40098a1f0c284323919b4ccdd | com.example.sewaan.mitra | SEWAAN MITRA |

- Ukuran kedua APK sama persis dengan Phase 18, tetapi SHA-256
  berbeda dan `libapp.so` berbeda, jadi kode baru masuk.
- `libapp.so` BERBEDA dari Phase 18 di kedua flavor
  (konsumen `cdefead5…` vs `118fa38b…`, mitra `0a60e2fd…` vs
  `3947abdf…`), jadi kode baru masuk ke kedua APK. Kedua
  `libapp.so` juga berbeda satu sama lain — entry point tidak
  tertukar.
- Kedua APK punya izin INTERNET, POST_NOTIFICATIONS, VIBRATE.
- Sidik jari sertifikat tanda tangan KEDUA APK SAMA:
  `5A:D9:35:68:6D:68:6D:1D:C1:DF:BB:43:3E:D9:19:11:F6:84:83:FD:63:AA:68:CD:B4:3D:C6:FD:6D:02:6B:11`
  (subject/issuer `C=ID, O=SEWAAN, OU=SEWAAN, CN=SEWAAN`) —
  sama dengan keystore tetap. Update dari APK Phase 18 bisa
  langsung menimpa tanpa uninstall.

## Release

- Aset Release `v0.1-sewaan` diganti dengan kedua APK
  terverifikasi ini (nama file tidak berubah).
- Tautan stabil terverifikasi TANPA login: keduanya HTTP 200,
  ukuran + SHA-256 sama persis dengan APK terverifikasi.
  - https://github.com/mencedel51-spec/sewaan-app/releases/download/v0.1-sewaan/sewaan-konsumen.apk
  - https://github.com/mencedel51-spec/sewaan-app/releases/download/v0.1-sewaan/sewaan-mitra.apk

## Keterbatasan yang masih diketahui

- ETA diverifikasi lewat test unit (pembulatan + label + status)
  dan pemeriksaan kode — BUKAN lewat uji live di perangkat.
  Uji live yang masih menunggu Riki: pesanan dengan pin rumah +
  mitra berbagi lokasi live saat di jalan — ETA harus muncul di
  detail pesanan; bila mitra belum berbagi lokasi atau pesanan
  tanpa pin, ETA tidak muncul.
- ETA memakai jarak garis lurus, bukan rute jalan; di gang
  berbelok, waktu sebenarnya bisa lebih lama. Tidak ada integrasi
  routing (Rp0).

## Next

- Antrean lama, satu ronde sekali: Pengingat Penilaian → Foto
  Depan Rumah → Info Pelanggan untuk Mitra → Urutkan Mitra →
  Radius Layanan → Tombol Darurat Mitra.
