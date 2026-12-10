# PHASE-22 — Pulihkan aturan mitra di transition_booking + suara notifikasi (SEWAAN)

## Summary

- Dua perbaikan dalam satu ronde (keduanya dibangun di atas kode
  Phase 21, commit `0bb91d7`):
  1. **Regresi KRITIS dari migrasi 0023 (Phase 17)** — semua aksi
     mitra mati. Diperbaiki di sini (migrasi 0026).
  2. **Cacat suara notifikasi mitra (Phase 18b)** — notifikasi
     muncul tanpa suara/getar. Diperbaiki di sini (channel baru).

## 1. Regresi 0023 — akar + perbaikan

- Bukti (11 Des 02:00 WIB): Riki ketuk Tolak pada
  SWN-20261211-0002 (pending, QRIS Rp75.000) -> error "SEWAAN:
  hanya mitra pemilik order yang boleh menolak" (P0001),
  padahal kepemilikan benar (users.role='customer',
  partner_profiles id 5f5acc6c = booking.partner_id).
- Akar: migrasi 0023 membangun ulang `transition_booking()` dari
  versi 0003 ("sama persis seperti 0003 + gate") — dan 0003
  mensyaratkan `(v_role='partner' AND v_is_owner_partner)` untuk
  semua aksi mitra. Syarat role itu SUDAH dihapus migrasi 0013
  (9 Des 2026): pendaftaran mitra normal tidak mengubah
  users.role, jadi aksi mitra cukup dibuktikan kepemilikan
  partner_profiles. Sejak 0023 masuk cloud (11 Des 01:14 WIB),
  TIDAK ADA mitra ber-role customer yang bisa Terima/Tolak/
  Berangkat/Mulai/Selesai order apa pun. Itu sebabnya Terima
  0001 berhasil 00:51 WIB (fungsi 0013 masih aktif) dan Tolak
  0002 gagal 02:00 WIB (fungsi 0023 sudah aktif).
- Diff terhadap fungsi yang sedang live di cloud membuktikan
  0023 menghilangkan LEBIH dari sekadar aturan Terima:
  - A1: cek `p_actor_id harus = auth.uid()` (anti-impersonasi);
  - E-H1: guard `require_paid_before_completed()` di completed;
  - P1-KOMISI: sinkronisasi snapshot komisi di bookings;
  - P1-F: reset flag `sewaan.internal_update` di akhir sukses;
  - `search_path = ''` + kualifikasi `public.` (0008/0013).
- Perbaikan — migrasi `0026_restore_partner_owner_gate.sql`:
  dasarnya file 0013 yang sudah benar, DITAMBAH gate 0023 di
  cabang pending -> accepted. Diff 0026 vs 0023 (file = versi
  live) diperiksa baris per baris sebelum commit: bedanya HANYA
  butir-butir pemulihan di atas + gate dipertahankan.
- Aplikasi: tombol Tolak di detail pesanan mitra kini menanyakan
  ALASAN ASLI lewat dialog (wajib diisi) — sebelumnya hanya
  mengirim placeholder 'Mitra: rejected'. Alasan itu yang
  diterima pelanggan di notifikasi penolakan.
- Pelajaran proses (dicatat di header 0026): "sama seperti
  0003" bukan bukti aman bila fungsi live sudah berubah sejak
  0003. Mulai ronde ini, setiap pembangunan ulang fungsi
  memakai file versi live terakhir sebagai dasar + diff
  sebelum commit, dan ada test regresi yang membaca file
  migrasinya (lihat bawah).

## 2. Suara notifikasi mitra (Phase 18b) — akar + perbaikan

- Bukti uji live Riki (11 Des 01:53 WIB, order
  SWN-20261211-0002): notifikasi orderan baru MUNCUL di
  notification shade tapi TANPA suara dan TANPA getar.
- Diagnosis jujur: kode lama SUDAH meminta Importance.max +
  playSound + enableVibration — jadi pengiriman bekerja, yang
  gagal hanya bunyi/getar. Penyebab paling mungkin: (a) channel
  lama di HP Riki sudah dalam keadaan bisu (Android TIDAK
  mengubah pengaturan channel yang sudah ada walau kode diubah),
  dan/atau (b) mode senyap/DND aktif (ikon lonceng dicoret di
  screenshot Riki). Keduanya di sisi HP, bukan logika aplikasi.
- Perbaikan — `lib/core/partner_order_notifier.dart`:
  - Channel DIPINDAH ke `sewaan_new_order_v2` (Importance.max +
    suara + getar) — channel segar dengan pengaturan benar.
  - Channel lama dihapus saat init supaya tidak membingungkan.
  - Pola getar kini EKSPLISIT (500ms, jeda 200ms, 500ms, jeda
    200ms, 500ms) — bukan lagi mengandalkan pola default sistem.
- Catatan untuk uji live: matikan DND/senyap saat menguji —
  bila DND tetap aktif, channel baru pun tidak berbunyi kecuali
  diizinkan menembus DND di Pengaturan > SEWAAN MITRA >
  Notifikasi > "Orderan baru".

## Migrasi 0026 (PERLU didorong Riki)

- Script gabungan `supabase/run-push-0025-0026.sh` mendorong
  0025 (foto rumah, Phase 21) + 0026 sekaligus. **Tetapi
  per Phase 23, Riki menjalankan script gabungan yang LEBIH
  BARU: `supabase/run-push-0025-0026-0027.sh`** (0025 + 0026
  + 0027 sekaligus). Lihat laporan Phase 23.
- Sampai 0026 didorong, aksi mitra di cloud TETAP RUSAK —
  APK baru saja tidak cukup; fungsi di database yang harus
  diganti.

## Files changed

- `supabase/migrations/0026_restore_partner_owner_gate.sql`
  (baru): transition_booking 0013 + gate 0023.
- `supabase/run-push-0025-0026.sh` (baru): script push psql
  untuk 0025 + 0026.
- `lib/core/partner_order_notifier.dart`: channel v2 + pola
  getar eksplisit + hapus channel lama saat init.
- `lib/features/partner/partner_booking_detail_page.dart`:
  dialog alasan Tolak (`_reject`); `_transition` menerima
  `note` opsional.
- `lib/features/booking/accept_gate.dart`: komentar diperbarui
  (gate 0023 dipulihkan di 0026).
- `test/partner_order_notifier_test.dart` (baru) — 4 test:
  channel aktif v2, importance max + suara + getar, pola
  getar eksplisit, detail notifikasi memakai channel v2.
- `test/transition_booking_migration_test.dart` (baru) — 6
  test regresi yang membaca file migrasi 0026: tanpa pola
  `v_role='partner' and v_is_owner_partner`, 5 cabang
  `v_is_owner_partner`, mitra pemilik tidak boleh
  membatalkan, gate QRIS dipertahankan, A1/E-H1/P1-KOMISI/
  P1-F/search_path dipulihkan, penolakan wajib alasan.
- `docs/PHASE-22-laporan.md` (baru) — laporan ini.
- Commit kode 18b: `64d80af`. Commit kode 22: `282c96b`.
  Commit laporan: lihat "Release".

## Build + APK verification

- `flutter test`: 155/155 lulus (4 test notifier + 6 test
  regresi migrasi baru).
- `flutter analyze --no-fatal-infos`: 0 error, 0 warning (142 info).
- Secret-scan pada diff: bersih.
- GitHub Actions run #48624712073 untuk commit `ef267a1`
  (kode 21 + 18b + 22 + laporan 21): SUCCEEDED dalam 7m6s
  (Analyze lulus, Tests lulus, keystore lulus, kedua APK
  dibangun dan diunggah).
- Verifikasi independen dari artifact Actions, sebelum
  mengganti Release:

| APK | Size | SHA-256 | Package | Label |
| --- | ---: | --- | --- | --- |
| SEWAAN (consumer) | 62,752,782 | 2a1a5bf47264ad17aea2102dfe6cb960e94e8e307427e3fda12986172b9010b7 | com.example.sewaan | SEWAAN |
| SEWAAN MITRA (partner) | 62,777,446 | 286654b997d9db59627e1a9a7645ad92d8fa10ef3670886067e6307fc14e5419 | com.example.sewaan.mitra | SEWAAN MITRA |

- `libapp.so` BERBEDA dari Phase 21 di kedua flavor
  (konsumen `48719c9a…` vs `ef9094cf…`, mitra `4e8d8b3b…` vs
  `0fa4efda…`), jadi kode baru masuk ke kedua APK. Kedua
  `libapp.so` juga berbeda satu sama lain — entry point tidak
  tertukar. (Konsumen ukurannya sama persis dengan Phase 21
  tapi isinya berbeda — perubahan 18b ada di kode bersama
  yang dikompilasi ke kedua flavor.)
- Kedua APK punya izin INTERNET, POST_NOTIFICATIONS, VIBRATE.
- Sidik jari sertifikat tanda tangan KEDUA APK SAMA:
  `5A:D9:35:68:6D:68:6D:1D:C1:DF:BB:43:3E:D9:19:11:F6:84:83:FD:63:AA:68:CD:B4:3D:C6:FD:6D:02:6B:11`
  (subject/issuer `C=ID, O=SEWAAN, OU=SEWAAN, CN=SEWAAN`) —
  sama dengan keystore tetap. Update dari APK Phase 21 bisa
  langsung menimpa tanpa uninstall.

## Release

- Aset Release `v0.1-sewaan` diganti dengan kedua APK
  terverifikasi ini (nama file tidak berubah).
- Tautan stabil terverifikasi TANPA login: keduanya HTTP 200,
  ukuran + SHA-256 sama persis dengan APK terverifikasi.
  - https://github.com/mencedel51-spec/sewaan-app/releases/download/v0.1-sewaan/sewaan-konsumen.apk
  - https://github.com/mencedel51-spec/sewaan-app/releases/download/v0.1-sewaan/sewaan-mitra.apk

## Keterbatasan yang masih diketahui

- Perbaikan aksi mitra (0026) dan suara notifikasi (18b)
  diverifikasi lewat test unit + pemeriksaan kode — BUKAN
  lewat uji live di perangkat. Uji live yang masih menunggu
  Riki (setelah migrasi 0025+0026 didorong):
  - Tolak SWN-20261211-0002 dengan alasan -> harus berhasil,
    pelanggan menerima notifikasi berisi alasan.
  - Terima pesanan tunai -> harus berhasil tanpa klaim.
  - Gate QRIS tetap menahan Terima tanpa klaim "Saya Sudah
    Bayar".
  - Pesanan baru saat aplikasi mitra tertutup (tidak
    force-kill) -> satu notifikasi KERAS (suara + getar);
    buka lagi -> tidak berulang. Uji dengan DND/senyap MATI.
- APK ini saja TIDAK memperbaiki aksi mitra bila migrasi
  0026 belum didorong — fungsi di database yang menentukan.

## Next

- Phase 23 (sudah dikerjakan, build menyusul): keputusan
  pembayaran admin via RPC (tombol Konfirmasi lunas / Tolak
  yang selama ini sukses palsu) + gate Terima menolak payment
  failed. Setelah itu antrean lama: Info Pelanggan untuk
  Mitra → Urutkan Mitra → Radius Layanan → Tombol Darurat
  Mitra.
