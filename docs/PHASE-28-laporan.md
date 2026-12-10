# PHASE-28 — Notifikasi tolak bayar admin sampai + alasan wajib + tanpa duplikat (SEWAAN)

## Summary

- Temuan Riki (11 Des 03:37 WIB): setelah admin menolak
  pembayaran, (a) TIDAK ADA notifikasi yang terlihat oleh
  mitra/pelanggan, dan (b) TIDAK ADA kolom alasan — dialog admin
  hanya Ya/Batal, sehingga alasan yang tercatat hanya generik.
- Bukti: penolakan 0008 (03:34 WIB) menulis 4 baris ke tabel
  notifications — 2x "Pesanan dibatalkan" (identik) + 2x
  "Pembayaran ditolak" (hampir identik), semuanya ke user yang
  sama karena Riki merangkap pelanggan+mitra. Jadi server MENULIS
  notifikasi, tapi tidak ada yang membacanya: halaman daftar
  notifikasi sudah ada (`notification_list_page.dart`) namun TIDAK
  punya rute/lonceng di kedua aplikasi, dan tidak ada kode yang
  menampilkan notifikasi itu sebagai notifikasi lokal. Klaim dialog
  "Mitra dan pelanggan diberi tahu" tidak benar dalam praktik —
  mitra/pelanggan hanya tahu bila membuka daftar pesanan.
- Alasan generik: `AdminApi.rejectPayment` selalu mengirim note
  default 'Pembayaran ditolak oleh admin' karena dialog tidak
  pernah meminta alasan — jejak 0008 mencatat note itu, bukan
  alasan asli.

## Perbaikan

### 1. Dialog Tolak admin WAJIB alasan
- Dialog Tolak pembayaran admin kini memakai helper bersama
  `askRejectReason` (yang sama dipakai Tolak mitra sejak Phase 25)
  — judul 'Tolak pembayaran', deskripsi akibat ("Pembayaran
  ditandai gagal (failed) dan pesanan dibatalkan. Mitra dan
  pelanggan diberi tahu."), kolom 'Alasan penolakan (wajib)',
  tombol 'Tolak Pembayaran' nonaktif selama kolom kosong.
  Batal = tidak ada penolakan. Satu dialog saja (tidak ada
  konfirmasi Ya/Batal kedua).
- Alasan diteruskan sebagai `p_note` ke RPC — alasan asli yang
  tercatat di jejak (`payment_events` / `admin_activity_logs` /
  `booking_status_history.note`), bukan note default generik.
- Helper `askRejectReason` kini berparameter (judul, deskripsi,
  label, hint, tombol) tanpa mengubah perilaku wajib-alasannya;
  pemanggil lama (Detail + Daftar mitra) tidak berubah.
- Perbaikan sampingan yang ditemukan test widget: controller teks
  dialog dulu dibuang langsung setelah `showDialog` kembali,
  padahal animasi keluar dialog masih memakainya. Dialog kini
  widget Stateful sendiri yang membuang controller di `dispose()`.

### 2. Notifikasi benar-benar sampai dan terlihat
- Lonceng di AppBar Beranda PELANGGAN dan MITRA
  (`notification_bell.dart`): badge jumlah belum dibaca; ketuk
  -> halaman daftar notifikasi; kembali -> hitung ulang. Bila
  hitung gagal (offline/belum masuk), lonceng tetap tampil tanpa
  badge.
- Rute baru `/customer/notifikasi` dan `/partner/notifikasi`
  (router; masing-masing flavor tetap di areanya).
- Halaman daftar notifikasi kini menandai dibaca saat dibuka
  (menutup TODO Phase 10) dan memuat ulang sekali supaya status
  dibaca langsung terlihat. Gagal menandai tidak menghalangi
  daftar tampil. RLS hanya mengizinkan perubahan `is_read`
  (guard 0002) — persis yang dipakai.
- Polling 30 detik di Beranda pelanggan & mitra kini juga
  menyampaikan notifikasi kotak masuk (`deliverUnreadInbox`):
  ambil baris belum dibaca -> tampilkan sebagai notifikasi lokal
  -> tandai dibaca. Mitra memakai channel v3 keras (bunyi jalur
  alarm + getar, mengikuti aturan Phase 26); pelanggan memakai
  kanal lembut (tanpa bunyi/getar keras — standar pelanggan).
  Gagal memuat/menandai tidak mematikan polling pesanan.
- Batasan jujur (sama seperti Phase 18): tanpa FCM, notifikasi
  lokal hanya muncul saat aplikasi berjalan. Yang berubah: begitu
  aplikasi dibuka, notifikasi keputusan admin muncul dalam 30
  detik + selalu ada di kotak masuk — bukan lagi hanya bisa
  diketahui dari daftar pesanan.

### 3. Alasan terlihat di detail + daftar pesanan
- Detail pesanan (timeline): pesanan batal/tolak kini menampilkan
  'Alasan: <note riwayat terakhir>' — mis. 'Pembayaran ditolak
  admin: bukti tidak valid'.
- Daftar Pesanan pelanggan & mitra: pesanan batal/tolak menampilkan
  'Alasan: ...' di kartu/barisnya (satu query batch
  `latestStatusNotes` untuk semua pesanan yang berakhir; gagal
  memuat alasan tidak menggagalkan daftar).

### 4. Duplikasi dihapus (migrasi 0028)
- Migrasi `0028_admin_payment_notify_once.sql`:
  - `notify_user()` kini diam bila flag transaksi-lokal
    `sewaan.skip_notify = 'true'`. Flag HANYA dinyalakan oleh
    `admin_set_payment_status` di sekitar pemanggilan
    `transition_booking`-nya; pemanggil lain tidak pernah
    menyalakannya.
  - `admin_set_payment_status` (salinan PERSIS 0027 kecuali
    cabang 'failed' — diff diperiksa sebelum commit): nyalakan
    flag -> `transition_booking` -> matikan flag (jalur sukses
    MAUPUN exception) -> kirim SATU notifikasi gabungan per
    penerima: 'Pembayaran ditolak' + alasan asli + '. Pesanan
    dibatalkan.' bila pesanan berhasil dibatalkan.
  - Satu peristiwa = satu baris per penerima (dari 2 baris).
    Cabang 'paid' tidak diubah (tidak ada duplikasi di sana).
  - `transition_booking` TIDAK disentuh di migrasi ini.
- Script `supabase/run-push-0028.sh` (pola yang sama seperti
  0025-0026-0027). **MIGRASI 0028 BELUM DI-CLOUD** — Riki harus
  menjalankannya (satu perintah). Sebelum itu aplikasi jalan
  dengan RPC 0027: alasan dari dialog tetap tercatat di jejak,
  hanya duplikasi notifikasi yang belum hilang.

## Files changed

- `supabase/migrations/0028_admin_payment_notify_once.sql` (baru).
- `supabase/run-push-0028.sh` (baru).
- `lib/core/notification_inbox.dart` (baru): ambil belum dibaca,
  hitung belum dibaca, tandai dibaca, + helper murni
  `inboxMessageFor`.
- `lib/features/notification/notification_bell.dart` (baru):
  lonceng + badge.
- `lib/features/notification/notification_list_page.dart`: tandai
  dibaca saat dibuka (+ muat ulang sekali).
- `lib/app/router.dart`: rute `notifikasi` di /customer dan
  /partner.
- `lib/core/partner_order_notifier.dart`: `deliverUnreadInbox`
  (channel v3 keras).
- `lib/core/customer_order_notifier.dart`: `deliverUnreadInbox`
  (kanal lembut).
- `lib/features/partner/partner_home_page.dart`: panggil
  `deliverUnreadInbox` di polling 30 detik + lonceng di AppBar.
- `lib/features/customer/customer_home_page.dart`: panggil
  `deliverUnreadInbox` di polling 30 detik + lonceng di AppBar.
- `lib/features/partner/reject_reason.dart`: parameter dialog +
  dialog jadi StatefulWidget (controller dibuang di dispose).
- `lib/features/admin/admin_payments_page.dart`: Tolak memakai
  dialog alasan wajib + kirim note ke RPC.
- `lib/features/booking/booking_timeline.dart`: 'Alasan: ...' di
  detail + helper murni `latestNoteForStatus`.
- `lib/data/repositories/partner_repository.dart`: batch
  `latestStatusNotes`.
- `lib/features/customer/orders_list_page.dart`: subtitle 'Alasan:'
  untuk pesanan batal/tolak.
- `lib/features/partner/partner_orders_page.dart`: baris 'Alasan:'
  untuk pesanan batal/tolak.
- `test/notification_inbox_test.dart` (baru) — 12 test: helper
  murni, migrasi 0028 (5 assert pola SQL), lonceng + daftar
  (widget, query gagal -> tetap tampil).
- `test/reject_reason_test.dart`: +4 widget test dialog kustom
  (tampil, nonaktif saat kosong, alasan dikembalikan, Batal ->
  null).
- `docs/PHASE-28-laporan.md` (baru) — laporan ini.
- Commit kode: `320474c`. Commit laporan: lihat "Release".

## Build + APK verification

- `flutter test`: 203/203 lulus (16 test baru).
- `flutter analyze --no-fatal-infos`: 0 error, 0 warning (155 info).
- Secret-scan pada diff: bersih.
- GitHub Actions run #48645713142 untuk commit `320474c`
  (kode 28 + laporan 27): SUCCEEDED dalam 7m20s (Analyze
  lulus, Tests lulus, keystore lulus, kedua APK dibangun dan
  diunggah).
- Verifikasi independen dari artifact Actions, sebelum
  mengganti Release:

| APK | Size | SHA-256 | Package | Label |
| --- | ---: | --- | --- | --- |
| SEWAAN (consumer) | 62,998,902 | b5f8049e844f4cc443409cb60683283e3523142ec86a59343e9ec634d49c0663 | com.example.sewaan | SEWAAN |
| SEWAAN MITRA (partner) | 63,039,958 | 2b295d3e0ae6b72f1f02baed20ca22301c07a36baf4e1e3746f49fbe6797a44d | com.example.sewaan.mitra | SEWAAN MITRA |

- `libapp.so` BERBEDA dari Phase 27 di kedua flavor
  (konsumen `e1783338…` vs `bd5c550a…`, mitra `abac09bd…` vs
  `cb8f9706…`). Kedua `libapp.so` juga berbeda satu sama lain —
  entry point tidak tertukar.
- Kedua APK punya izin INTERNET, POST_NOTIFICATIONS, VIBRATE,
  dan ACCESS_NOTIFICATION_POLICY (Phase 26).
- Sidik jari sertifikat tanda tangan KEDUA APK SAMA:
  `5A:D9:35:68:6D:68:6D:1D:C1:DF:BB:43:3E:D9:19:11:F6:84:83:FD:63:AA:68:CD:B4:3D:C6:FD:6D:02:6B:11`
  (subject/issuer `C=ID, O=SEWAAN, OU=SEWAAN, CN=SEWAAN`) —
  sama dengan keystore tetap. Update dari APK Phase 27 bisa
  langsung menimpa tanpa uninstall.

## Release

- Aset Release `v0.1-sewaan` diganti dengan kedua APK
  terverifikasi ini (nama file tidak berubah).
- Tautan stabil terverifikasi TANPA login: keduanya HTTP 200,
  ukuran + SHA-256 sama persis dengan APK terverifikasi.
  - https://github.com/mencedel51-spec/sewaan-app/releases/download/v0.1-sewaan/sewaan-konsumen.apk
  - https://github.com/mencedel51-spec/sewaan-app/releases/download/v0.1-sewaan/sewaan-mitra.apk

## Keterbatasan yang masih diketahui

- Perbaikan diverifikasi lewat test + verifikasi APK — BUKAN
  lewat uji live di perangkat. Uji live yang masih menunggu Riki
  (dengan APK ini, setelah migrasi 0028 didorong):
  1. Admin Tolak pembayaran QRIS dengan alasan (mis. 'bukti
     tidak valid') -> mitra melihat notifikasi + alasan; pelanggan
     melihat notifikasi + alasan; TIDAK ADA duplikat (satu baris
     per penerima di tabel notifications).
  2. Lonceng di Beranda menampilkan badge; ketuk -> daftar
     notifikasi menampilkan baris penolakan; kembali -> badge
     hilang.
  3. Detail pesanan yang dibatalkan menampilkan 'Alasan:
     Pembayaran ditolak admin: ...'; daftar Pesanan juga
     menampilkan alasan yang sama.
  4. Batal di dialog alasan -> tidak ada penolakan (pesanan dan
     pembayaran tidak berubah).
- Tanpa migrasi 0028, uji (1) tetap mencatat alasan di jejak
  tetapi duplikat notifikasi masih muncul (2 baris per penerima).

## Next

- Info Pelanggan untuk Mitra — MASIH MENUNGGU pilihan cakupan
  Riki (kartu di detail / riwayat pelanggan / keduanya). Jangan
  dibangun sebelum Riki memilih.
- Sesudah itu: Urutkan Mitra → Radius Layanan → Tombol Darurat
  Mitra.
