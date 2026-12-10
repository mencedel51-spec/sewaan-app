# PHASE-26 — Notifikasi keras mitra menembus senyap/DND (SEWAAN)

## Summary

- Permintaan Riki (11 Des 03:21 WIB): mitra sering memakai mode
  senyap — notifikasi orderan baru harus tetap bunyi + getar
  walau HP dalam mode senyap atau Jangan Ganggu (DND), supaya
  orderan tidak hilang saat peluncuran.
- Batasan jujur yang WAJIB dipahami: Android TIDAK mengizinkan
  aplikasi memaksa bunyi menembus senyap tanpa izin pengguna.
  "Akses Jangan Ganggu" harus diberikan mitra sendiri di
  Pengaturan sistem. Tanpa izin itu, notifikasi tetap mengikuti
  aturan senyap biasa — aplikasi tidak mengklaim sebaliknya,
  dan menampilkan status "belum diizinkan".
- Pendekatan dua lapis (keduanya diterapkan):
  1. Suara notifikasi dialihkan ke jalur ALARM (bukan jalur
     dering biasa) — volume alarm terpisah dari volume dering,
     dan alarm selalu lolos DND.
  2. Channel notifikasi diatur `setBypassDnd(true)` lewat kode
     native — hanya efektif bila izin DND sudah diberikan.

## Perbaikan

- Channel aktif baru `sewaan_new_order_v3` (ganti v2):
  `audioAttributesUsage: AudioAttributesUsage.alarm` di channel
  DAN di detail notifikasi; channel lama v1 + v2 dihapus saat
  `init()` supaya channel lama yang mungkin bisu tidak dipakai
  lagi. Importance tetap max, suara + getar tetap, pola getar
  tetap `[0, 500, 200, 500, 200, 500]`.
- Native baru `lib/core/dnd_access.dart` + `MainActivity.kt`
  (MethodChannel `sewaan/dnd_access` — channel native pertama
  di aplikasi ini):
  - `isDndAccessGranted` — `NotificationManager
    .isNotificationPolicyAccessGranted` (API 23+; di bawah itu
    true karena DND tidak ada).
  - `applyBypassDnd` — `channel.setBypassDnd(true)` lalu
    `createNotificationChannel` (API 26+); false bila channel
    kosong atau izin belum diberikan.
  - `openDndSettings` — buka halaman Pengaturan "Akses Jangan
    Ganggu" untuk aplikasi ini (deep-link `package:`; fallback
    ke halaman umum bila perangkat tidak mendukungnya).
- `AndroidManifest.xml`: izin baru
  `ACCESS_NOTIFICATION_POLICY` (+ komentar Bahasa Indonesia:
  izin hanya untuk memeriksa + mengatur bypass; pemberian izin
  tetap di tangan mitra di Pengaturan).
- Beranda mitra (`partner_home_page.dart`): kartu status jujur
  tepat di bawah saklar "Online - siap menerima pesanan":
  - Izin diberikan -> baris hijau ringkas "Notifikasi keras:
    aktif" + penjelasan orderan tetap bunyi/getar walau senyap.
  - Belum + panduan belum tampil -> kartu panduan amber lengkap
    (penjelasan lembut + "Buka Pengaturan" + "Nanti saja").
  - Belum + panduan sudah ditampilkan -> baris amber ringkas
    "Notifikasi keras: belum diizinkan" + tombol kecil
    "Izinkan". Panduan lengkap TIDAK muncul lagi.
  - Status dimuat saat halaman dibuka, saat pull-to-refresh,
    dan saat aplikasi kembali dari Pengaturan
    (`WidgetsBindingObserver`, `didChangeAppLifecycleState`).
  - Penanda "panduan sudah tampil" disimpan di
    SharedPreferences (`sewaan_dnd_guide_shown`).
- Tidak ada migrasi database. Cakupan: hanya notifikasi
  orderan baru mitra; notifikasi pelanggan tidak diubah.

## Files changed

- `lib/core/dnd_access.dart` (baru): wrapper MethodChannel +
  helper murni `shouldShowDndGuide`.
- `lib/core/partner_order_notifier.dart`: channel v3, alarm,
  hapus channel lama v1+v2, panggil `applyBypassDnd` saat init.
- `android/app/src/main/kotlin/com/example/sewaan/MainActivity.kt`:
  MethodChannel native `sewaan/dnd_access` (3 metode).
- `android/app/src/main/AndroidManifest.xml`: izin
  `ACCESS_NOTIFICATION_POLICY`.
- `lib/features/partner/partner_home_page.dart`: kartu status /
  panduan + observer siklus hidup.
- `test/dnd_access_test.dart` (baru) — 7 test: wrapper
  MethodChannel (mock: granted true/false, lempar -> false,
  apply kirim channelId, openSettings) + 4 kombinasi
  `shouldShowDndGuide`.
- `test/partner_order_notifier_test.dart`: channel v3, legacy
  v1+v2, audio alarm di channel + detail.
- `docs/PHASE-26-laporan.md` (baru) — laporan ini.
- Commit kode: `bafea36`. Commit laporan: lihat "Release".

## Build + APK verification

- `flutter test`: 185/185 lulus (7 test baru).
- `flutter analyze --no-fatal-infos`: 0 error, 0 warning (147 info).
- Secret-scan pada diff: bersih.
- Catatan: kode Kotlin native hanya dikompilasi di GitHub
  Actions (VM `flutter test` tidak mengompilasi Kotlin) —
  build Actions yang lulus di bawah ini adalah bukti
  kompilasinya.
- GitHub Actions run #48640348925 untuk commit `601384a`
  (kode 26 + laporan 25): SUCCEEDED dalam 9m22s (Analyze
  lulus, Tests lulus, keystore lulus, kedua APK dibangun dan
  diunggah).
- Verifikasi independen dari artifact Actions, sebelum
  mengganti Release:

| APK | Size | SHA-256 | Package | Label |
| --- | ---: | --- | --- | --- |
| SEWAAN (consumer) | 62,834,946 | 8055408d0d1f4f32142c8e884f70e68d86c72909d0f42aeedaab08a7d3c7dca8 | com.example.sewaan | SEWAAN |
| SEWAAN MITRA (partner) | 62,876,002 | 6038a75b1b8589d537d12cd3da66ac8739e07bdd344e5e54a62d9a1c5ce55cbf | com.example.sewaan.mitra | SEWAAN MITRA |

- `libapp.so` BERBEDA dari Phase 25 di kedua flavor
  (konsumen `d40ba426…` vs `775cde50…`, mitra `2c3922f3…` vs
  `18c0ff8e…`). Kedua `libapp.so` juga berbeda satu sama lain —
  entry point tidak tertukar.
- Kedua APK punya izin INTERNET, POST_NOTIFICATIONS, VIBRATE,
  dan izin baru ACCESS_NOTIFICATION_POLICY.
- Sidik jari sertifikat tanda tangan KEDUA APK SAMA:
  `5A:D9:35:68:6D:68:6D:1D:C1:DF:BB:43:3E:D9:19:11:F6:84:83:FD:63:AA:68:CD:B4:3D:C6:FD:6D:02:6B:11`
  (subject/issuer `C=ID, O=SEWAAN, OU=SEWAAN, CN=SEWAAN`) —
  sama dengan keystore tetap. Update dari APK Phase 25 bisa
  langsung menimpa tanpa uninstall.

## Release

- Aset Release `v0.1-sewaan` diganti dengan kedua APK
  terverifikasi ini (nama file tidak berubah).
- Tautan stabil terverifikasi TANPA login: keduanya HTTP 200,
  ukuran + SHA-256 sama persis dengan APK terverifikasi.
  - https://github.com/mencedel51-spec/sewaan-app/releases/download/v0.1-sewaan/sewaan-konsumen.apk
  - https://github.com/mencedel51-spec/sewaan-app/releases/download/v0.1-sewaan/sewaan-mitra.apk

## Keterbatasan yang masih diketahui

- Perbaikan diverifikasi lewat test unit + verifikasi APK +
  kompilasi Kotlin di Actions — BUKAN lewat uji live di
  perangkat. Uji live yang masih menunggu Riki (dengan APK
  ini, di HP mitra):
  1. HP mode SENYAP (dering mati) -> pesanan baru HARUS bunyi
     + getar.
  2. HP mode JANGAN GANGGU + izin sudah diberikan lewat kartu
     di Beranda mitra -> pesanan baru HARUS bunyi + getar.
  3. Tanpa izin DND -> kartu HARUS menampilkan "Notifikasi
     keras: belum diizinkan" (bukan "aktif").
  4. Kartu panduan muncul SEKALI saja; setelah "Nanti saja",
     yang tampil baris ringkas + tombol "Izinkan".
- Catatan: Uji 2 suara notifikasi dari antrean sebelumnya
  (bunyi dengan DND/senyap MATI) juga masih menunggu APK ini.

## Next

- Phase 27 (sudah dikode, commit `0df4498`): detail pesanan
  pelanggan bisa digulir, tombol "Batalkan Pesanan" tercapai
  di layar kecil. Build 27 dipicu setelah laporan ini.
- Sesudah itu antrean lama: Info Pelanggan untuk Mitra →
  Urutkan Mitra → Radius Layanan → Tombol Darurat Mitra.
