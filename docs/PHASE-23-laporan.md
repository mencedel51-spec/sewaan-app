# PHASE-23 — Keputusan pembayaran admin benar-benar bekerja (SEWAAN)

## Summary

- Temuan kedua yang mendesak (11 Des 02:10 WIB): tombol admin di
  halaman Pembayaran — Konfirmasi lunas DAN Tolak — ternyata
  TIDAK BERFUNGSI sama sekali, dan penolakan bayar tidak
  menghentikan pesanan. Diperbaiki di ronde ini (migrasi 0027 +
  aplikasi). Dua masalah sekaligus:
  1. **Sukses palsu** — tombol menampilkan toast sukses padahal
     tidak ada yang berubah di database.
  2. **Celah desain** — kalaupun penolakan berhasil, pesanan
     tetap jalan: mitra masih bisa Terima, tanpa pemberitahuan.

## Akar masalah (dibuktikan, bukan diduga)

- Bukti: Riki ketuk Tolak pada pembayaran Rp75.000 pesanan
  SWN-20261211-0002 (payment `3876a52c`) -> toast "Pembayaran
  ditolak". Cek cloud DUA KALI sesudahnya: payment tetap
  `unpaid`, `updated_at` tidak berubah (18:52:56 UTC).
- Kode lama (`admin_payments_page.dart:79` dan
  `AdminApi.confirmManualPayment`): update status langsung via
  PostgREST (`update({'status': 'failed'})` /
  `update({'status': 'paid', 'paid_at': ...})`).
- TIDAK ADA kebijakan RLS yang mengizinkan klien mengubah status
  payments. Yang ada hanya `payments_update_proof` (pelanggan
  mengubah bukti miliknya sendiri, trigger `guard_payments_proof_update`
  menolak perubahan status oleh klien). Header migrasi 0020
  sendiri menulis: "status pembayaran tetap hanya diubah
  admin/sistem (tidak ada kebijakan UPDATE status untuk klien).
  Konfirmasi admin ujung-ke-ujung masih menunggu Edge Function
  confirm-manual-payment di-deploy."
- PostgREST TIDAK error bila RLS memblokir update — hasilnya 0
  baris, diam-diam. Aplikasi tidak memeriksa hasilnya, jadi
  kegagalan diam-diam dilaporkan sebagai sukses.
- Edge Function confirm-manual-payment BELUM di-deploy (CLI
  mati), dan RPC 0008-nya (`confirm_manual_payment`) HANYA
  service_role + WAJIB bukti transfer (QRIS tidak punya bukti,
  hanya klaim) — jadi jalur itu pun tidak bisa dipakai apa
  adanya untuk QRIS.

## Perbaikan — RPC admin_set_payment_status (migrasi 0027)

- `public.admin_set_payment_status(p_payment_id, p_to_status,
  p_note)` — SECURITY DEFINER, hanya untuk pengguna
  `users.role='admin'` (cek `public.is_admin()` dari
  `auth.uid()`). Execute di-grant HANYA ke `authenticated`
  (dicabut dari public); fungsi sendiri yang memeriksa admin.
- **'paid'** (Konfirmasi lunas): kunci baris payment, hanya
  `unpaid`/`pending` yang bisa diproses, lalu UPDATE status +
  `paid_at` + `confirmed_by` (guard di WHERE: 0 baris = race,
  jangan lanjut) + INSERT `payment_events` ('paid',
  'admin_confirmed') + INSERT `admin_activity_logs`
  ('confirm_payment') + notifikasi pelanggan ("Pembayaran
  diterima") dan mitra ("Pembayaran lunas — pesanan bisa
  diterima").
- **'failed'** (Tolak): UPDATE status + `confirmed_by` + jejak
  `payment_events` ('failed') + `admin_activity_logs`
  ('reject_payment') + notifikasi kedua pihak, lalu pesanan
  DIBATALKAN lewat `transition_booking(..., 'cancelled',
  admin, 'Pembayaran ditolak admin: ...')` — jadi mitra
  melihat pesanan batal (bukan lagi "Baru") dan pelanggan
  menerima notifikasi pembatalan. Bila pesanan tidak bisa
  dibatalkan (sudah bukan pending/accepted), pembayaran TETAP
  failed dan hasilnya dilaporkan jujur di jsonb
  (`booking_cancelled=false` + `booking_note`) — transaksi
  tidak dibatalkan seluruhnya.
- **Tunai DITOLAK di RPC** — kebijakan konfirmasi tunai
  (Q-a..Q-d) belum diputuskan; jangan konfirmasi/tolak tunai
  dari modul ini. UI sudah menyembunyikan tombolnya untuk
  tunai; RPC menegakkannya di server.
- **Gate Terima diperketat** — `transition_booking` dibangun
  ulang dari file 0026 (BUKAN dari 0003 — pelajaran Phase 22)
  + SATU tambahan: Terima juga ditolak bila ada payment
  non-tunai berstatus 'failed'. Diff 0027 vs 0026 (bagian
  transition_booking) diverifikasi: HANYA 12 baris gate itu.
- **Aplikasi jujur** — `AdminApi.update` kini memakai
  `.select()` dan memeriksa ada baris yang berubah; 0 baris =
  lempar exception (sukses palsu tidak mungkin lagi — berlaku
  untuk SEMUA modul admin, bukan hanya Pembayaran).
  `confirmManualPayment` dan `rejectPayment` baru memanggil
  RPC dan memeriksa hasil jsonb lewat `parsePaymentDecision`
  (murni, di-test): `ok` harus true, selain itu lempar dengan
  alasan server. Halaman Pembayaran menampilkan hasil apa
  adanya ("Pembayaran ditolak — pesanan dibatalkan" vs
  "Pembayaran ditolak. Pesanan sudah ... — tidak bisa
  dibatalkan otomatis").

## Migrasi 0025 + 0026 + 0027 — MASUK CLOUD (terverifikasi)

- Riki menjalankan `supabase/run-push-0025-0026-0027.sh`.
- Verifikasi live (11 Des 02:28 WIB, lewat konektor read-only):
  - `schema_migrations`: 0025, 0026, 0027 tercatat.
  - `bookings.house_photo_url` ada; bucket
    `booking_house_photos` ada (public).
  - `transition_booking` live: TANPA pola
    `v_role='partner' and v_is_owner_partner`, gate klaim ADA,
    gate failed ADA.
  - `admin_set_payment_status` live: SECURITY DEFINER, ACL
    `{postgres=X, authenticated=X}` (public tidak punya akses).
- Artinya: foto depan rumah (Phase 21), aksi mitra (Phase 22),
  dan keputusan pembayaran admin (Phase 23) SEMUANYA kini
  aktif di cloud. Uji live-nya tinggal di perangkat Riki
  (lihat bawah).

## Files changed

- `supabase/migrations/0027_admin_payment_decision.sql`
  (baru): RPC + transition_booking (0026 + gate failed).
- `supabase/run-push-0025-0026-0027.sh` (baru): script push
  psql untuk 0025 + 0026 + 0027.
- `lib/features/admin/admin_service.dart`:
  `AdminApi.update` (verifikasi baris), `confirmManualPayment`
  (via RPC), `rejectPayment` (baru, via RPC),
  `parsePaymentDecision` (baru, murni).
- `lib/features/admin/admin_payments_page.dart`: Tolak via
  RPC + laporan jujur soal pembatalan; teks konfirmasi Tolak
  menjelaskan pesanan ikut dibatalkan.
- `test/transition_booking_migration_test.dart`: grup baru
  untuk 0027 (5 test: RPC + hanya admin, paid/failed/tunai,
  tolak membatalkan pesanan, transition_booking bebas pola
  regresi, gate failed).
- `test/admin_payment_decision_test.dart` (baru) — 3 test
  `parsePaymentDecision`: ok:true lolos, ok:false lempar
  dengan alasan, hasil kosong/bukan map lempar.
- `docs/PHASE-23-laporan.md` (baru) — laporan ini.
- Commit kode: `40b73a1`. Commit laporan: lihat "Release".

## Build + APK verification

- `flutter test`: 163/163 lulus (5 test migrasi 0027 + 3 test
  parser baru).
- `flutter analyze --no-fatal-infos`: 0 error, 0 warning (145 info).
- Secret-scan pada diff: bersih.
- GitHub Actions run #48626894134 untuk commit `bd5cdce`
  (kode 21 + 18b + 22 + 23 + laporan 21 + 22): SUCCEEDED
  dalam 8m12s (Analyze lulus, Tests lulus, keystore lulus,
  kedua APK dibangun dan diunggah).
- Verifikasi independen dari artifact Actions, sebelum
  mengganti Release:

| APK | Size | SHA-256 | Package | Label |
| --- | ---: | --- | --- | --- |
| SEWAAN (consumer) | 62,752,782 | 1a9100cd2d22553c48b47dea047ae2c03a5eef194b76486b99e5562a25ed157f | com.example.sewaan | SEWAAN |
| SEWAAN MITRA (partner) | 62,777,446 | c07695a7913b7d4cf98d349fa4b0167f0acb50f8e332823a55f8a728944950c0 | com.example.sewaan.mitra | SEWAAN MITRA |

- `libapp.so` BERBEDA dari Phase 22 di kedua flavor
  (konsumen `c3ffb161…` vs `48719c9a…`, mitra `61cb3c4a…` vs
  `4e8d8b3b…`), jadi kode baru masuk ke kedua APK. Kedua
  `libapp.so` juga berbeda satu sama lain — entry point tidak
  tertukar. (Ukuran APK sama persis dengan Phase 22 karena
  perubahan 23 hanya di kode admin bersama; isi libapp.so
  membuktikan kode berubah.)
- Kedua APK punya izin INTERNET, POST_NOTIFICATIONS, VIBRATE.
- Sidik jari sertifikat tanda tangan KEDUA APK SAMA:
  `5A:D9:35:68:6D:68:6D:1D:C1:DF:BB:43:3E:D9:19:11:F6:84:83:FD:63:AA:68:CD:B4:3D:C6:FD:6D:02:6B:11`
  (subject/issuer `C=ID, O=SEWAAN, OU=SEWAAN, CN=SEWAAN`) —
  sama dengan keystore tetap. Update dari APK Phase 22 bisa
  langsung menimpa tanpa uninstall.

## Release

- Aset Release `v0.1-sewaan` diganti dengan kedua APK
  terverifikasi ini (nama file tidak berubah).
- Tautan stabil terverifikasi TANPA login: keduanya HTTP 200,
  ukuran + SHA-256 sama persis dengan APK terverifikasi.
  - https://github.com/mencedel51-spec/sewaan-app/releases/download/v0.1-sewaan/sewaan-konsumen.apk
  - https://github.com/mencedel51-spec/sewaan-app/releases/download/v0.1-sewaan/sewaan-mitra.apk

## Keterbatasan yang masih diketahui

- Keputusan pembayaran admin diverifikasi lewat test unit +
  pemeriksaan definisi fungsi live di cloud — BUKAN lewat uji
  live di perangkat. Uji live yang masih menunggu Riki (dengan
  APK ini + migrasi sudah masuk cloud):
  1. Admin ketuk Tolak pada payment SWN-20261211-0002 ->
     payment harus jadi 'failed' DI CLOUD (bukan hanya toast)
     + pesanan jadi 'cancelled' + mitra melihatnya batal.
  2. Admin ketuk Konfirmasi lunas pada pesanan QRIS yang
     sudah diklaim -> payment jadi 'paid' di cloud + mitra
     bisa Terima.
  3. Setelah penolakan: mitra Terima diblokir (gate failed).
- Edge Function confirm-manual-payment tetap BELUM di-deploy;
  tidak lagi dibutuhkan untuk alur ini (RPC menggantikannya).
  RPC 0008 service_role-only tetap ada dan tidak dipakai
  aplikasi.
- Ditemukan saat ronde ini (BELUM diperbaiki): toggle
  aktif/nonaktif pengguna di admin (admin_users_page) memakai
  `users_update_own` — admin mengubah pengguna LAIN
  kemungkinan juga gagal diam-diam selama ini; sejak ronde
  ini ia akan menampilkan error jujur, bukan sukses palsu.
  Perlu kebijakan RLS admin untuk users — masuk antrean
  perbaikan berikutnya bila Riki menyetujui.

## Next

- Antrean lama, satu ronde sekali: Info Pelanggan untuk Mitra
  → Urutkan Mitra → Radius Layanan → Tombol Darurat Mitra.
