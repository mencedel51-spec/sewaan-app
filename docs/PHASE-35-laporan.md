# PHASE-35 — Tombol Darurat Mitra (SEWAAN)

## Summary

- Perintah Riki (11 Des 07:47 WIB): "Kerjakan saja semua yang
  sudah kita bahas tanpa perlu bertanya lagi" — kerjakan seluruh
  sisa antrean berurutan tanpa jeda.
- Kuncian Riki 9 Des 2026, 08:35 WIB (poin 12): mitra dalam
  keadaan tidak aman di lapangan menekan tombol darurat; admin
  langsung mendapat peringatan + lokasi live mitra.
- Keputusan desain (detail kecil diputuskan sendiri, dicatat di
  sini):
  - Tombol merah lebar penuh **"DARURAT — Butuh Bantuan"**
    selalu terlihat di Beranda Mitra, setelah baris statistik
    dan sebelum daftar menu.
  - Menekan tombol membuka **dialog konfirmasi dulu** — ketukan
    tidak sengaja tidak membangunkan admin. Teks konfirmasi
    menjelaskan admin SEWAAN akan diberitahu dan menerima
    lokasi mitra saat ini, hanya untuk keadaan tidak aman di
    lapangan, dan ini BUKAN panggilan polisi/ambulans; bila
    bahaya langsung, mitra juga harus menelepon 110/112.
  - Bila mitra sudah punya peringatan aktif, Beranda Mitra
    menampilkan **banner peringatan aktif** (merah, sejak kapan)
    dengan tombol "Batalkan peringatan". Menekan DARURAT lagi
    menanyakan apakah mengirim ulang dengan lokasi terbaru —
    bukan duplikasi diam-diam.
  - Alur lokasi: posisi saat ini dulu; bila GPS/izin gagal,
    posisi terakhir yang diketahui; bila keduanya gagal,
    peringatan tetap dikirim tanpa lokasi dan mitra diberitahu
    jujur bahwa admin sudah diberitahu tanpa lokasi.
  - Peringatan melampirkan ID pesanan aktif mitra bila ada
    (`accepted`, `on_the_way`, atau `in_progress`), supaya
    admin melihat pesanan terkait dan lokasi live terbaru.
  - Baris peringatan menyimpan **snapshot lokasi saat tombol
    ditekan** (`lat`/`lng` nullable untuk kasus tanpa lokasi).
  - Trigger database memberitahu **semua admin** lewat inbox
    `notifications` yang sudah ada. Tanpa FCM, aplikasi admin
    yang sepenuhnya mati tidak bisa dibangunkan; selama aplikasi
    admin terbuka, jalur inbox/badge/halaman adalah mekanisme
    penyampaiannya.
  - Admin melihat peringatan di halaman khusus **Peringatan
    Darurat** (aktif dulu), lengkap dengan nama mitra, waktu,
    kode pesanan, tautan Maps snapshot, lokasi live terbaru bila
    ada, dan "Tandai selesai" dengan catatan opsional.
  - Dashboard admin punya menu Peringatan Darurat dengan
    **badge jumlah peringatan aktif**.
  - Peringatan tidak pernah dihapus — riwayat audit. Mitra atau
    admin yang menyelesaikannya.
  - Tidak ada unique index yang mencegah beberapa peringatan
    aktif per mitra. Klien mencegah duplikat tidak sengaja;
    kirim ulang yang disengaja dengan lokasi lebih segar tetap
    dimungkinkan.

## Perbaikan

### 1. Tabel peringatan + notifikasi admin (migrasi 0031 — BARU)
- `supabase/migrations/0031_partner_emergency_alerts.sql`:
  - Tabel `partner_emergency_alerts`: `id`, `partner_id`,
    nullable `booking_id`, nullable `lat`/`lng` (CHECK rentang),
    `status` (`active`/`resolved`), `created_at`, `resolved_at`,
    `resolved_by`, `resolution_note`.
  - Index `(status, created_at desc)` dan
    `(partner_id, created_at desc)`.
  - RLS aktif; grant `select, insert, update` ke
    `authenticated`. Mitra hanya bisa select/insert/update
    peringatannya sendiri (lewat
    `partner_profiles.user_id = auth.uid()`); admin bisa
    select/update semua. **Tidak ada policy delete.**
  - Trigger AFTER INSERT
    `partner_emergency_alerts_notify_admins` (SECURITY DEFINER,
    `search_path = ''`): mencari nama tampilan mitra, lalu
    memanggil `notify_user` untuk setiap `public.users` dengan
    role `admin` — judul `DARURAT: Mitra butuh bantuan`, tipe
    `emergency`, waktu WIB, URL Maps bila lokasi diketahui,
    atau kalimat eksplisit bila lokasi tidak diketahui.
- **Migrasi 0031 BELUM DI-CLOUD.** Riki harus menjalankan
  `bash supabase/run-push-0031.sh` di Termux (setelah 0030).
  Sebelum itu, tombol darurat GAGAL mengirim (tabel belum ada)
  dan mitra melihat kegagalan yang jujur; halaman Peringatan
  Darurat admin menampilkan error. Fungsi aplikasi lain tetap
  jalan.

### 2. Tombol darurat + banner (aplikasi mitra)
- `lib/features/partner/emergency_button.dart` (baru):
  `EmergencyButton` (teks/ikon putih di `Colors.red.shade700`,
  keadaan sibuk menonaktifkan + menampilkan progres) dan
  `ActiveEmergencyBanner` (banner merah muda, teks "aktif
  sejak", tombol batal).
- `lib/features/partner/partner_home_page.dart`: memuat
  peringatan aktif setelah profil dimuat dan saat reload;
  mengirim/membatalkan peringatan; menangani fallback lokasi
  dan pencarian pesanan aktif; banner + tombol disisipkan di
  dashboard.
- `lib/core/emergency_alert.dart` (baru): `emergencyMapsUrl`,
  `emergencyAlertStatusLabel`, `emergencyAlertTimeText`
  (format hari/bulan/waktu Indonesia, zona waktu perangkat),
  `emergencyConfirmText`.

### 3. Repository
- `lib/data/repositories/emergency_alert_repository.dart`
  (baru): `sendAlert`, `myActiveAlert`, `resolveAlert`,
  `listAlerts`, `countActiveAlerts`, `latestLiveLocation`.
  `listAlerts` menyertakan `partner_profiles(display_name)`
  dan `bookings(booking_code)`, diurutkan status lalu terbaru.
  `latestLiveLocation` membaca `partner_live_locations` per
  ID pesanan (best-effort).

### 4. Halaman admin + badge + rute
- `lib/features/admin/admin_emergency_alerts_page.dart`
  (baru): hanya admin, polling 30 detik, pull-to-refresh,
  keadaan error/kosong, dialog catatan penyelesaian, buka Maps
  lewat `url_launcher`. `EmergencyAlertCard` stateless agar
  bisa diuji.
- `lib/features/admin/admin_dashboard_page.dart`: menu
  Peringatan Darurat + badge jumlah aktif + navigasi; helper
  `_countBadge` dipakai bersama Chat Bantuan dan Peringatan
  Darurat.
  - Catatan proses: saat mengedit, `_countBadge` sempat
    tersisip ke baris konstruktor karena edit tidak unik —
    diperbaiki dan dipindah ke akhir kelas sebelum commit.
- `lib/app/router.dart`: rute `/admin/peringatan-darurat`.

### 5. Perbaikan migrasi 0030 (dilakukan dalam ronde ini)
- Riki menjalankan `bash supabase/run-push-0030.sh` 11 Des
  08:23 WIB dan GAGAL: `ERROR: cannot change name of view
  column "lat_public" to "max_service_radius_km"` (baris 57).
  Transaksi rollback penuh — database tidak berubah, aman
  dijalankan ulang setelah diperbaiki. Verifikasi sisi WhatsApp:
  cloud berisi 0029, belum 0030, kolom
  `max_service_radius_km` tidak ada.
- Penyebab: 0030 lama menaruh kolom baru di TENGAH definisi
  view `partner_profiles_public` (setelah `total_jobs`),
  sehingga `lat_public` bergeser dari posisi 9 ke 10. Postgres
  menolaknya di `CREATE OR REPLACE VIEW`: kolom yang ada harus
  tetap nama, urutan, dan tipenya; kolom baru hanya boleh
  ditambah DI AKHIR.
- Perbaikan (commit `a1f6b1b`): kolom radius dipindah ke akhir
  daftar view (setelah `created_at`, posisi 12). Karena 0030
  belum pernah berhasil diterapkan di mana pun, file 0030 yang
  ada diperbaiki langsung (bukan migrasi pengganti).
- Pengujian: cluster Postgres 16 lokal yang meniru bentuk
  skema cloud persis (enum `partner_verification`, tabel
  minimal, view 0008, role anon/authenticated/service_role).
  0030 lama gagal dengan error YANG SAMA persis; 0030 baru
  sukses — view 12 kolom (posisi 1–11 tidak berubah), mitra
  terverifikasi dengan radius 3 terlihat dengan koordinat
  dibulatkan `-6.12, 106.57`, CHECK menolak radius 150.
  Assert test migrasi diperbarui (radius harus setelah
  `created_at`).
- **0030 yang diperbaiki SUDAH DI-PUSH (commit `a1f6b1b`) —
  BOLEH dijalankan ulang** `bash supabase/run-push-0030.sh`.
  Sebelum 0030 masuk cloud, filter radius Phase 34 tidak
  berfungsi (radius terbaca null) dan menyimpan Profil Mitra
  gagal karena patch menyertakan kolom yang belum ada.

## Build: gagal sekali, lalu sukses

- Build pertama #48690463808 (headSha `e62b93a`) GAGAL di
  langkah Analyze (1m3s): `flutter analyze --no-fatal-infos`
  menemukan **0 error, 3 warning** — dan warning menggagalkan
  build sesuai aturan workflow. Ketiganya
  `unnecessary_cast` di file baru Phase 35:
  `emergency_alert_repository.dart:37:18`,
  `:55:17`, `:131:17`.
- Pelajaran: grep analyze yang di-pipe (`| grep " error |
  warning "`) TIDAK menangkap warning ini — kemungkinan karena
  kode warna ANSI di output yang di-pipe. Sejak ronde ini,
  analyze SELALU dialihkan ke file lalu grep file-nya, dan
  exit code diperiksa langsung tanpa pipe. Perintah yang benar:
  `flutter analyze --no-fatal-infos > /tmp/analyze.log 2>&1;
  echo $?` lalu `grep -cE "warning •|error •" /tmp/analyze.log`.
- Perbaikan (commit `4efef45`): ketiga cast yang tidak perlu
  dihapus (`(rows as Map<String, dynamic>)` dan dua `row as
  EmergencyAlert?` — tipe sudah tepat tanpa cast).
- Build ulang #48703188778 (headSha `4efef45`) SUCCEEDED
  (8m28s): Analyze lulus, Tests lulus, keystore lulus, kedua
  APK dibangun dan diunggah. Kesimpulan run diperiksa langsung
  (`gh run view`: success, headSha 4efef45).
- Pelajaran lain: dua `flutter test` yang berjalan bersamaan
  mengisi /tmp (tmpfs 512 MB) sampai penuh dan membuat test
  crash dengan "No space left on device". /tmp dibersihkan
  (APK ronde lama dihapus), proses test yang macet dimatikan,
  lalu test dijalankan SEKALI dan lulus. Jangan menjalankan
  dua `flutter test` bersamaan; bersihkan /tmp di awal setiap
  ronde verifikasi APK.

## Files changed

- `supabase/migrations/0031_partner_emergency_alerts.sql` (baru).
- `supabase/run-push-0031.sh` (baru).
- `lib/core/emergency_alert.dart` (baru).
- `lib/data/repositories/emergency_alert_repository.dart` (baru).
- `lib/features/partner/emergency_button.dart` (baru).
- `lib/features/partner/partner_home_page.dart`: tombol +
  banner + alur kirim/batal.
- `lib/features/admin/admin_emergency_alerts_page.dart` (baru).
- `lib/features/admin/admin_dashboard_page.dart`: menu + badge
  + navigasi.
- `lib/app/router.dart`: rute `/admin/peringatan-darurat`.
- `test/emergency_alert_test.dart` (baru) — 12 test: helper
  murni, teks konfirmasi, tombol (ketuk/sibuk/kontras), banner
  (batal/kontras), kartu admin (aktif/selesai/tanpa
  lokasi/lokasi live), migrasi 0031 (tabel/RLS/trigger).
- `supabase/migrations/0030_partner_service_radius.sql`
  (diperbaiki): kolom radius di akhir view.
- `test/partner_radius_test.dart` (diperbaiki): assert view
  radius setelah `created_at`.
- `docs/PHASE-35-laporan.md` (baru) — laporan ini.
- Commit kode Phase 35: `e22b1c0`. Commit perbaikan 0030:
  `a1f6b1b`. Commit perbaikan analyze: `4efef45`. Commit
  laporan: lihat "Release".

## Build + APK verification

- `flutter test`: 296/296 lulus (284 dasar Phase 34 + 12 test
  baru).
- `flutter analyze --no-fatal-infos`: 0 error, 0 warning (170
  info — semuanya info gaya yang sudah ada sebelumnya).
- Secret-scan pada diff: bersih.
- GitHub Actions run #48703188778 untuk commit `4efef45`:
  SUCCEEDED. Kesimpulan run diperiksa langsung (`gh run view`:
  success, headSha 4efef45).
- Verifikasi independen dari artifact Actions, sebelum
  mengganti Release:

| APK | Size | SHA-256 | Package | Label |
| --- | ---: | --- | --- | --- |
| SEWAAN (consumer) | 63,278,282 | 0fd5189970bb8b3527ccd79f7bd83291ece4d73eb2565c7c5095c59e505e2ed2 | com.example.sewaan | SEWAAN |
| SEWAAN MITRA (partner) | 63,270,182 | 2a9087cdae62b4a0445722fbc94f27da32100d2a6d5bd217383807175bb7111d | com.example.sewaan.mitra | SEWAAN MITRA |

- `libapp.so` BERBEDA dari Phase 34 di kedua flavor
  (konsumen `2445f5a0…` vs `6e8bc39d…`, mitra `9bd82fca…` vs
  `34a7fa04…`). Kedua `libapp.so` juga berbeda satu sama lain —
  entry point tidak tertukar.
- Kedua APK punya izin INTERNET, POST_NOTIFICATIONS, VIBRATE,
  ACCESS_NOTIFICATION_POLICY, ACCESS_FINE_LOCATION,
  ACCESS_COARSE_LOCATION, dan USE_FULL_SCREEN_INTENT.
- Sidik jari sertifikat tanda tangan KEDUA APK SAMA:
  `5A:D9:35:68:6D:68:6D:1D:C1:DF:BB:43:3E:D9:19:11:F6:84:83:FD:63:AA:68:CD:B4:3D:C6:FD:6D:02:6B:11`
  (subject `C=ID, O=SEWAAN, OU=SEWAAN, CN=SEWAAN`) — sama dengan
  keystore tetap. Update dari APK Phase 34 bisa langsung menimpa
  tanpa uninstall.

## Release

- Aset Release `v0.1-sewaan` diganti dengan kedua APK
  terverifikasi ini (nama file tidak berubah).
- Tautan stabil terverifikasi TANPA login: keduanya terunduh,
  ukuran + SHA-256 sama persis dengan APK terverifikasi.
  (Unduhan pertama tautan mitra sempat gagal karena gangguan
  jaringan sesaat — file tidak terbentuk; unduhan ulang
  berhasil penuh 63.270.182 byte dengan SHA yang cocok.)
  - https://github.com/mencedel51-spec/sewaan-app/releases/download/v0.1-sewaan/sewaan-konsumen.apk
  - https://github.com/mencedel51-spec/sewaan-app/releases/download/v0.1-sewaan/sewaan-mitra.apk

## Keterbatasan yang masih diketahui

- Perbaikan diverifikasi lewat test + verifikasi APK — BUKAN
  lewat uji live di perangkat. Uji live yang masih menunggu
  Riki (setelah migrasi 0031 di-push DAN APK ini terpasang):
  1. Mitra menekan DARURAT -> batal di dialog konfirmasi ->
     tidak ada peringatan yang dibuat.
  2. Mitra menekan DARURAT -> konfirmasi -> peringatan
     terkirim dengan lokasi saat ini.
  3. Admin menerima notifikasi inbox, badge dashboard
     bertambah, halaman Peringatan Darurat menampilkan
     peringatan.
  4. Tautan Maps snapshot membuka lokasi yang benar.
  5. Bila terikat pesanan aktif, lokasi live terbaru tampil
     bila ada.
  6. Mitra membatalkan peringatan aktifnya sendiri -> banner
     hilang.
  7. Mitra mengirim lagi, admin menyelesaikan dengan catatan.
  8. GPS mati/izin ditolak -> peringatan tetap terkirim tanpa
     lokasi dan mitra diberitahu jujur.
  9. Aplikasi admin yang sepenuhnya mati TIDAK bisa
     dibangunkan tanpa FCM — jangan klaim push ke aplikasi
     yang mati.
- Uji live Phase 32 (kartu Info Pelanggan, butuh migrasi
  0029 — SUDAH DI-CLOUD), uji live Phase 33 (urutkan mitra),
  uji live Phase 34 (radius, butuh migrasi 0030 — perbaikan
  sudah di-push, menunggu Riki menjalankan ulang), dan uji
  live ojol Phase 31 masih menunggu Riki.

## Next

- **Antrean peluncuran SELESAI**: Phase 32, 33, 34, dan 35
  sudah dikode, dibangun, diverifikasi, dan dirilis. Yang
  masih menunggu Riki sebelum peluncuran sore ini:
  1. Jalankan ulang `bash supabase/run-push-0030.sh`
     (perbaikan sudah di-push, commit `a1f6b1b`).
     - **Selesai 11 Des 10:16 WIB:** Riki menjalankan ulang;
       diverifikasi langsung — 0030 ada di cloud.
  2. Jalankan `bash supabase/run-push-0031.sh`.
  3. Uji live (daftar di atas + uji live Phase 32/33/34/31).
- Sesudah peluncuran: rencana kerja baru Riki 11 Des 08:20
  WIB: kerjakan sisa backlog SEWAAN satu per satu sampai
  habis, ~2 tugas/hari (daftar backlog dihitung ulang +
  dikirim Riki setelah peluncuran).
- Mode Lokasi TIDAK DIKERJAKAN (perintah 04:59 WIB dibatalkan
  Riki 05:00 WIB). Pendaftaran nomor HP DITOLAK Riki 11 Des
  07:43 WIB — jangan dibangun.
