# PHASE-25 — Dialog alasan Tolak juga di daftar Pesanan (SEWAAN)

## Summary

- Temuan uji live Riki (11 Des 03:07 WIB, Uji 1): Tolak
  SWN-20261211-0002 dari halaman DAFTAR Pesanan berhasil —
  booking jadi `rejected`, payment jadi `expired` di cloud,
  jadi perbaikan Tolak Phase 22 BEKERJA live. Tapi alasan yang
  tercatat hanya placeholder `Mitra: rejected`, dan tidak ada
  dialog alasan yang muncul.
- Penyebab: dialog alasan Tolak hanya dipasang di halaman
  Detail pesanan (`partner_booking_detail_page.dart`). Tombol
  Tolak di daftar Pesanan (`partner_orders_page.dart:314`)
  memanggil `_transition(b, 'rejected')` langsung, dan
  `_transition` di sana selalu mengirim note
  `Mitra: $toStatus` tanpa bertanya alasan.
- Perbaikan: tombol Tolak di daftar WAJIB menampilkan dialog
  alasan yang sama seperti di Detail. Dialog dipindah jadi
  helper bersama supaya kedua halaman tidak bisa berbeda
  diam-diam lagi.

## Perbaikan

- Helper bersama baru `lib/features/partner/reject_reason.dart`:
  - `askRejectReason(context)` — dialog alasan (judul 'Tolak
    pesanan', label 'Alasan penolakan (wajib)', hint 'cth:
    jadwal bentrok', tombol 'Batal' / 'Tolak Pesanan';
    tombol Tolak nonaktif selama kolom kosong). Mengembalikan
    alasan yang sudah dinormalisasi, atau null bila Batal.
  - `normalizeRejectReason(input)` — pangkas spasi; null bila
    kosong atau persis placeholder `Mitra: rejected`.
  - `transitionNote({toStatus, reason})` — penolakan WAJIB
    alasan asli (melempar `ArgumentError` bila kosong /
    placeholder — gagal keras, bukan placeholder diam-diam);
    status lain memakai label default `Mitra: $toStatus`.
- Detail pesanan: `_reject()` memakai `askRejectReason`
  (perilaku sama seperti sebelumnya, dialog dipindah ke helper).
  `_transition` di Detail kini memakai `transitionNote`
  (penjaga yang sama).
- Daftar Pesanan: tombol Tolak kini memanggil `_reject(b)`
  baru — dialog dulu, bila Batal tidak ada transisi, bila
  alasan diisi baru `_transition(b, 'rejected', note: reason)`.
  `_transition` di daftar kini memakai `transitionNote` (dulu
  hardcode `Mitra: $toStatus`).
- Tidak ada perubahan migrasi / database: alasan penolakan
  sudah mengalir ke `booking_status_history` dan notifikasi
  pelanggan lewat `transition_booking` yang sama.

## Files changed

- `lib/features/partner/reject_reason.dart` (baru): dialog +
  normalisasi + penjaga catatan.
- `lib/features/partner/partner_booking_detail_page.dart`:
  `_reject()` memakai helper bersama; `_transition` memakai
  `transitionNote`.
- `lib/features/partner/partner_orders_page.dart`: tombol Tolak
  memakai `_reject(b)`; `_transition` memakai `transitionNote`.
- `test/reject_reason_test.dart` (baru) — 7 test: normalisasi
  (pangkas / kosong / placeholder / alasan yang menyebut
  'rejected' tetap lolos) dan `transitionNote` (tolak + alasan
  asli / tolak tanpa alasan melempar / status lain default).
- `test/partner_order_notifier_test.dart`: hanya judul grup
  disesuaikan (Phase 26 mengubah channel — lihat laporan 26);
  tidak ada perubahan perilaku di ronde ini.
- `docs/PHASE-25-laporan.md` (baru) — laporan ini.
- Commit kode: `fe8d914`. Commit laporan: lihat "Release".

## Build + APK verification

- `flutter test`: 178/178 lulus (7 test baru).
- `flutter analyze --no-fatal-infos`: 0 error, 0 warning (147 info).
- Secret-scan pada diff: bersih.
- GitHub Actions run #48637642160 untuk commit `32b8410`
  (kode 25 + laporan 24): SUCCEEDED dalam 7m51s (Analyze
  lulus, Tests lulus, keystore lulus, kedua APK dibangun dan
  diunggah).
- Verifikasi independen dari artifact Actions, sebelum
  mengganti Release:

| APK | Size | SHA-256 | Package | Label |
| --- | ---: | --- | --- | --- |
| SEWAAN (consumer) | 62,752,782 | e28f2191f0c28768f4b65e7fd45c8e90ee4591d1c98621aa5e84d1c49f213746 | com.example.sewaan | SEWAAN |
| SEWAAN MITRA (partner) | 62,793,830 | 297a2cda953e0f7dd17485d23dd4b352af0046964e48f4c42aa6ff19764f310b | com.example.sewaan.mitra | SEWAAN MITRA |

- `libapp.so` BERBEDA dari Phase 24 di kedua flavor
  (konsumen `775cde50…` vs `5858e9ac…`, mitra `18c0ff8e…` vs
  `20542170…`). Catatan: router bersama (`lib/app/router.dart`)
  mengimpor halaman mitra, jadi perubahan kode mitra ikut
  mengubah libapp.so flavor konsumen — itu wajar, bukan
  anomali. Kedua `libapp.so` juga berbeda satu sama lain —
  entry point tidak tertukar.
- Kedua APK punya izin INTERNET, POST_NOTIFICATIONS, VIBRATE.
- Sidik jari sertifikat tanda tangan KEDUA APK SAMA:
  `5A:D9:35:68:6D:68:6D:1D:C1:DF:BB:43:3E:D9:19:11:F6:84:83:FD:63:AA:68:CD:B4:3D:C6:FD:6D:02:6B:11`
  (subject/issuer `C=ID, O=SEWAAN, OU=SEWAAN, CN=SEWAAN`) —
  sama dengan keystore tetap. Update dari APK Phase 24 bisa
  langsung menimpa tanpa uninstall.

## Release

- Aset Release `v0.1-sewaan` diganti dengan kedua APK
  terverifikasi ini (nama file tidak berubah).
- Tautan stabil terverifikasi TANPA login: keduanya HTTP 200,
  ukuran + SHA-256 sama persis dengan APK terverifikasi.
  - https://github.com/mencedel51-spec/sewaan-app/releases/download/v0.1-sewaan/sewaan-konsumen.apk
  - https://github.com/mencedel51-spec/sewaan-app/releases/download/v0.1-sewaan/sewaan-mitra.apk

## Keterbatasan yang masih diketahui

- Perbaikan diverifikasi lewat test unit + verifikasi APK —
  BUKAN lewat uji live di perangkat. Uji live yang masih
  menunggu Riki (dengan APK ini, pesanan pending baru):
  1. Tolak dari DAFTAR Pesanan → dialog alasan HARUS muncul.
  2. Isi alasan (mis. "jadwal bentrok") → alasan asli tercatat
     di `booking_status_history` (bukan `Mitra: rejected`).
  3. Tekan Batal di dialog → pesanan tetap pending, tidak ada
     transisi.
  4. Tolak dari Detail tetap seperti sebelumnya (dialog muncul,
     alasan tercatat).
- Catatan: pesanan SWN-20261211-0002 sudah `rejected` dari uji
  live sebelumnya, jadi uji ini butuh pesanan pending baru.

## Next

- Phase 26 (sudah dikode, commit `bafea36`): notifikasi keras
  mitra menembus senyap/DND — channel v3 + suara jalur alarm +
  bypass DND + panduan izin satu kali di Beranda mitra. Build
  26 dipicu setelah laporan ini.
- Sesudah itu antrean lama: Info Pelanggan untuk Mitra →
  Urutkan Mitra → Radius Layanan → Tombol Darurat Mitra.
