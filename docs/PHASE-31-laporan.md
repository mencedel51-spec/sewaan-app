# PHASE-31 — Notifikasi orderan baru mitra gaya ojol + layar "pesanan masuk" + hitung mundur 30 detik (SEWAAN)

## Summary

- Perintah Riki (11 Des 04:32 WIB, dikuatkan 04:39 WIB setelah
  melihat contoh gambar): notifikasi terima orderan seperti apk
  ojol. Temuan awalnya: notifikasi orderan 0011 BUNYI tapi TIDAK
  BERGETAR saat HP mode senyap.
- Ronde ini sempat DIKODE PENUH sebagai Phase 29 (commit
  `a24a4a6`, test 225/225) lalu DITUNDA atas keputusan Riki
  04:36 WIB dan DIBATALKAN dari main (revert `7b4a2ef`).
  Setelah melihat contoh gambar, Riki membatalkan penundaan
  04:39 WIB: ronde DIBANGUN setelah Phase 30, ditambah hitung
  mundur.
- Phase 31 = kode parkir itu dikembalikan + tambahan baru:
  hitung mundur 30 detik dan layar "pesanan masuk" seperti
  contoh gambar. TIDAK ADA migrasi di ronde ini.

## Perbaikan

### 1. Getar langsung menembus senyap (dari kode parkir)
- Diagnosis (uji Riki 11 Des 04:26 WIB, pesanan 0011): bunyi
  JALAN, getar TIDAK. Channel v3 sudah benar (enableVibration +
  pola eksplisit); yang menekan getar adalah SISTEM: getar
  channel notifikasi mengikuti mode dering HP — mode senyap
  menekan getar notifikasi, sementara suara jalur alarm lolos.
- Perbaikan: getar LANGSUNG lewat `android.os.Vibrator`
  (MethodChannel `sewaan/vibrate`, `lib/core/strong_vibration.dart`)
  tiap orderan baru masuk — panggilan perangkat keras ini TIDAK
  ditekan mode senyap/DND. Getar channel tetap dipertahankan
  sebagai lapisan kedua. Pola: 500ms getar, 200ms jeda, 500ms,
  200ms, 500ms.
- Izin `VIBRATE` di manifest (sudah ada sejak Phase 26).

### 2. Notifikasi ongoing + aksi Terima/Tolak + ulang 30 detik
- Notifikasi orderan baru `ongoing` (tidak bisa di-swipe hilang)
  sampai mitra bertindak; dibatalkan saat pesanan tidak lagi
  pending (termasuk setelah restart aplikasi — ID notifikasi
  stabil per pesanan, bukan hashCode acak).
- Tombol TERIMA / TOLAK di notifikasi. TERIMA: aplikasi dibuka
  dan transisi Terima dicoba langsung; berhasil -> buka detail,
  gagal (mis. gate QRIS: pelanggan belum klaim bayar) -> buka
  layar "pesanan masuk" (Phase 31) supaya mitra bisa mengetuk
  TERIMA lagi di sana. TOLAK / ketuk badan -> layar "pesanan
  masuk"; penolakan tetap wajib alasan (dialog Phase 25) yang
  tidak bisa diketik dari notifikasi.
- Pengingat berkala: pesanan yang masih pending dan belum
  direspons dibunyikan + digetarkan ulang tiap polling (30 detik),
  maks 10x total (~5 menit), lalu berhenti.
- `fullScreenIntent` + kategori alarm: tampil penuh di layar
  kunci / heads-up di atas aplikasi lain (izin
  USE_FULL_SCREEN_INTENT di manifest).

### 3. Hitung mundur 30 detik (BARU di Phase 31)
- `lib/core/order_alert_cycle.dart` (logika murni, bisa diuji):
  satu putaran = 30 detik; `remainingInCycle` dijepit 0..30;
  label "Sisa X detik"; badan notifikasi kini
  "Total Rp... • Sisa 30 detik — ketuk untuk melihat pesanan."
- Hitung mundur = durasi SATU putaran bunyi + getar keras,
  BUKAN auto-tolak. Pesanan tetap pending mengikuti SOP 15 menit
  + aturan backup mitra 15 menit. Layar menampilkan keterangan
  ini ("Bukan auto-tolak — pesanan tetap menunggu sampai kamu
  bertindak.").
- Hitung mundur berdetak tiap detik di LAYAR "pesanan masuk"
  (Timer Dart) dan direset ke 30 tiap putaran baru dimulai
  (notifier menandai tiap `showNewOrder` lewat
  `lastAlertCycle`). Notifikasi Android TIDAK berdetak per detik:
  update notifikasi memicu bunyi channel, jadi per detik akan
  membunyikan alarm tiap detik — karena itu notifikasi hanya
  membawa teks statis "Sisa 30 detik" per putaran.

### 4. Layar "pesanan masuk" (BARU di Phase 31)
- `lib/features/partner/incoming_order_page.dart`, rute baru
  `/partner/pesanan-masuk/:id` (router).
- Mengikuti contoh gambar yang disetujui Riki: kartu hijau
  emerald "SEWAAN / SEWAAN MITRA" + "ORDERAN BARU", layanan,
  harga besar, chip Pelanggan / Alamat (+ patokan bila ada) /
  Jarak, hitung mundur live, tombol TOLAK abu-abu + TERIMA hijau
  besar (tinggi 56).
- Catatan jujur: gambar contoh itu KONSEP, bukan notifikasi
  Android asli. Notifikasi standar tidak bisa tampil persis
  seperti kartu itu — jadi kartu ini tinggal di LAYAR aplikasi,
  dan notifikasi standar tetap ada sebagai jalan masuknya.
- Data dimuat seperti halaman detail mitra: pesanan penuh
  (`getBookingById`), nama pelanggan (`bookedCustomerNames`),
  nama layanan (`myServices`). Gagal memuat -> layar error
  dengan jalan ke detail (tidak menjebak mitra di layar kosong).
- Jarak: garis lurus ke pin rumah pelanggan, HANYA bila pin ada
  DAN posisi terakhir HP mitra diketahui
  (`getLastKnownPosition` — TIDAK meminta izin lokasi di momen
  ini, tidak seperti `currentPosition`). Bila salah satu tidak
  ada, chip jarak disembunyikan — jangan tampilkan angka yang
  salah. Format Indonesia ("0,8 km" / "850 m").
- Status pesanan diperiksa tiap 5 detik: bila sudah tidak pending,
  layar ditinggalkan sendiri (diterima -> detail; ditolak/
  dibatalkan -> kembali). Gagal memuat sesaat (offline) TIDAK
  menutup layar.
- TERIMA di layar: transisi langsung; berhasil -> batalkan
  notifikasi + buka detail; gagal -> pesan jujur, tetap di layar.
  TOLAK di layar: dialog alasan wajib (helper Phase 25 yang sama);
  berhasil -> batalkan notifikasi + kembali.
- Pesanan yang sudah tidak pending saat layar dibuka: tampil
  statusnya + tombol ke detail, bukan kartu orderan masuk.

## Files changed

- `lib/core/strong_vibration.dart` (baru, dari parkir): getar
  langsung via MethodChannel `sewaan/vibrate`.
- `lib/core/partner_order_notifier.dart`: getar langsung tiap
  orderan baru; ongoing + full-screen + kategori alarm + aksi
  TERIMA/TOLAK; ID notifikasi stabil; badan notifikasi membawa
  "Sisa 30 detik" (Phase 31); `lastAlertCycle` (Phase 31).
- `lib/core/partner_notified_orders.dart` (dari parkir): daftar
  persisten + helper fresh/still-pending/stale + maks 10x.
- `lib/core/order_alert_cycle.dart` (baru, Phase 31): putaran 30
  detik, sisa detik, label, badan notifikasi, event putaran.
- `lib/features/partner/incoming_order_page.dart` (baru, Phase 31):
  kartu hijau + layar pesanan masuk + hitung mundur live.
- `lib/features/partner/partner_home_page.dart`: aksi notifikasi
  kini membuka layar pesanan masuk (TERIMA berhasil tetap ke
  detail); pengingat ulang tiap 30 detik; batalkan notifikasi
  pesanan yang sudah tidak pending.
- `lib/app/router.dart`: rute `/partner/pesanan-masuk/:id`.
- `android/app/src/main/AndroidManifest.xml` (dari parkir):
  izin `USE_FULL_SCREEN_INTENT`.
- `android/app/src/main/kotlin/com/example/sewaan/MainActivity.kt`
  (dari parkir): MethodChannel `sewaan/vibrate` (+ DND yang sudah
  ada sejak Phase 26).
- `test/strong_vibration_test.dart` (baru, dari parkir).
- `test/partner_notified_orders_test.dart` (baru, dari parkir).
- `test/partner_order_notifier_test.dart` (dari parkir): channel v3
  + detail ojol + parse aksi + ID stabil.
- `test/order_alert_cycle_test.dart` (baru, Phase 31) — 7 test:
  putaran 30 detik, sisa detik, jepit 0..30, label, badan
  notifikasi, kesamaan event.
- `test/incoming_order_page_test.dart` (baru, Phase 31) — 7 test
  widget: isi kartu lengkap, chip jarak hilang bila tidak ada
  jarak, alamat tanpa patokan, callback tombol, tombol nonaktif +
  spinner saat sibuk, hitung mundur 0, kontras >= 4.5, rute.
- `docs/PHASE-31-laporan.md` (baru) — laporan ini.
- Commit kode: `7433c02` (termasuk revert-of-revert `f0298f2`
  yang mengembalikan kode parkir `a24a4a6`). Commit laporan:
  lihat "Release".

## Build + APK verification

- `flutter test`: 244/244 lulus (230 dasar Phase 30 + parkir
  ojol + 14 test baru Phase 31).
- `flutter analyze --no-fatal-infos`: 0 error, 0 warning (159
  info — semuanya info gaya yang sudah ada sebelumnya, termasuk
  `deprecated_member_use` material.dart di seluruh codebase).
- Secret-scan pada diff: bersih.
- Catatan proses: perintah push + test setelah mengembalikan kode
  parkir sempat terputus restart runtime — push sudah masuk,
  test dijalankan ulang manual: 230/230 lulus. Tidak ada yang
  hilang.
- GitHub Actions run #48671313339 untuk commit `7433c02`:
  SUCCEEDED dalam 9m15s (Analyze lulus, Tests lulus, keystore
  lulus, kedua APK dibangun dan diunggah). Kesimpulan run
  diperiksa langsung (`gh run view`: success, headSha 7433c02).
- Verifikasi independen dari artifact Actions, sebelum
  mengganti Release:

| APK | Size | SHA-256 | Package | Label |
| --- | ---: | --- | --- | --- |
| SEWAAN (consumer) | 63,081,442 | 61094b4533e8ba8374c889d44561032e2eaab803219ffb2e3b824b5df5f48671 | com.example.sewaan | SEWAAN |
| SEWAAN MITRA (partner) | 63,073,342 | 9e9d57a3a78a54b2224c8a868f51ec23874d8d5c327237ebba6a0581fd7ea57a | com.example.sewaan.mitra | SEWAAN MITRA |

- `libapp.so` BERBEDA dari Phase 30 di kedua flavor
  (konsumen `906caf91…` vs `88112a69…`, mitra `4dc72388…` vs
  `6708cffd…`). Kedua `libapp.so` juga berbeda satu sama lain —
  entry point tidak tertukar.
- Kedua APK punya izin INTERNET, POST_NOTIFICATIONS, VIBRATE,
  dan ACCESS_NOTIFICATION_POLICY.
- Sidik jari sertifikat tanda tangan KEDUA APK SAMA:
  `5A:D9:35:68:6D:68:6D:1D:C1:DF:BB:43:3E:D9:19:11:F6:84:83:FD:63:AA:68:CD:B4:3D:C6:FD:6D:02:6B:11`
  (subject `C=ID, O=SEWAAN, OU=SEWAAN, CN=SEWAAN`) — sama dengan
  keystore tetap. Update dari APK Phase 30 bisa langsung menimpa
  tanpa uninstall.
- Cacat yang ketangkap test sebelum rilis: keterangan kecil
  putih-70% di atas kartu hijau hanya 4.07 (di bawah batas
  kontras 4.5) — diperbaiki ke putih-85% (~5.2) sebelum commit.

## Release

- Aset Release `v0.1-sewaan` diganti dengan kedua APK
  terverifikasi ini (nama file tidak berubah; diunggah dengan
  nama file yang benar — pelajaran Phase 30 soal sintaks
  `file#nama` yang tidak mengganti nama).
- Tautan stabil terverifikasi TANPA login: keduanya terunduh,
  ukuran + SHA-256 sama persis dengan APK terverifikasi.
  - https://github.com/mencedel51-spec/sewaan-app/releases/download/v0.1-sewaan/sewaan-konsumen.apk
  - https://github.com/mencedel51-spec/sewaan-app/releases/download/v0.1-sewaan/sewaan-mitra.apk
- TIDAK ADA migrasi di ronde ini (hanya kode aplikasi).

## Keterbatasan yang masih diketahui

- Perbaikan diverifikasi lewat test + verifikasi APK — BUKAN
  lewat uji live di perangkat. Uji live yang masih menunggu Riki
  (dengan APK ini, HP mitra dalam MODE SENYAP):
  1. Buat pesanan baru (pelanggan lain / Riki sebagai pelanggan)
     -> HP mitra BUNYI KERAS + BERGETAR KUAT walau mode senyap.
  2. Notifikasi tidak bisa di-swipe hilang; tombol TERIMA /
     TOLAK ada di notifikasi.
  3. Ketuk notifikasi (atau saat HP terkunci, layar penuh
     terbuka) -> layar "pesanan masuk" hijau dengan layanan,
     harga besar, pelanggan, alamat, jarak (bila pin + posisi
     diketahui), dan hitung mundur yang berdetak 30 -> 0.
  4. Tiap 30 detik (selama masih pending, maks ~5 menit) bunyi +
     getar berulang dan hitung mundur mulai lagi dari 30.
  5. TERIMA di layar -> pesanan diterima, buka detail.
     TOLAK di layar -> dialog alasan wajib -> pesanan ditolak.
  6. Hitung mundur 0 BUKAN auto-tolak: biarkan saja -> pesanan
     tetap pending (SOP 15 menit tetap berlaku).
- Batasan jujur (sama seperti Phase 18): tanpa FCM, notifikasi
  hanya muncul saat aplikasi mitra berjalan (foreground /
  background). Aplikasi yang dimatikan total tetap tidak bisa
  dibangunkan.
- Perilaku full-screen intent saat HP terkunci + bunyi/getar di
  mode Jangan Ganggu (DND) belum teruji live — baru lewat kode
  (channel v3 + bypass DND + getar langsung).

## Next

- Info Pelanggan untuk Mitra — MASIH MENUNGGU pilihan cakupan
  Riki (kartu di detail / riwayat pelanggan / keduanya). Jangan
  dibangun sebelum Riki memilih.
- Sesudah itu: Urutkan Mitra → Radius Layanan → Tombol Darurat
  Mitra.
- Mode Lokasi TIDAK DIKERJAKAN (perintah 04:59 WIB dibatalkan
  Riki 05:00 WIB — gambar itu referensi video rekrut, bukan
  permintaan fitur). Tetap TERKUNCI 9 Des, belum dibangun.
