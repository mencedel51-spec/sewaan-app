# PHASE-30 — Hapus kalimat lapor di kartu garansi + kartu kategori Beranda terbaca penuh (SEWAAN)

## Summary

- Perintah Riki (11 Des 04:34 WIB) + screenshot Beranda mode
  gelap:
  - (a) Hapus kalimat kedua kartu garansi: "Lapor lewat
    Pengaduan dan sertakan foto; admin mengatur perbaikan
    gratisnya." Sisakan hanya: "Garansi 7 hari — kerjaan kurang
    beres? Diperbaiki gratis."
  - (b) Poles Beranda supaya lebih enak dilihat/digunakan: nama
    kategori terpotong ("Sewa Kebutuhan Ha...") dan deskripsi
    terpotong ("Belanja harian, antar jemput, d...").
- Bukan fitur baru. Hero banner TIDAK dikembalikan. Warna/logo/
  tagline tidak berubah. Kebijakan garansi 7 hari TIDAK dibatalkan
  — hanya kalimat penjelasnya yang dihapus dari kartu.

## Perbaikan

### 1. Kartu garansi hanya berisi janji garansi
- `lib/widgets/guarantee_banner.dart`: kalimat kedua + spacer-nya
  dihapus. Banner kini hanya menampilkan "Garansi 7 hari —
  kerjaan kurang beres? Diperbaiki gratis."
- Widget ini dipakai bersama di Beranda, detail layanan,
  checkout, dan struk — kalimat itu hilang dari semua tempat
  tersebut sekaligus. Itu pembacaan yang setia dari perintah
  Riki (hapus kalimatnya, bukan hanya sembunyikan di Beranda).
- Diperiksa: tidak ada teks aplikasi lain yang masih memakai
  kalimat yang dihapus. Kalimat itu kini hanya muncul di komentar
  kode (penjelasan penghapusan), bukan di teks yang terlihat
  pengguna.

### 2. Kartu kategori Beranda terbaca penuh
- Widget kartu baru `lib/widgets/beranda_category_card.dart`
  dipakai bersama untuk "Sewa Kontrakan" dan semua kategori
  database — satu tampilan, tidak ada lagi dua gaya kartu yang
  bisa menyimpang:
  - Ikon 28, jarak ikon-judul 10.
  - Judul 14px (tetap semibold), maks 2 baris, ellipsis.
  - Jarak judul-deskripsi 4.
  - Deskripsi 14px, tinggi baris 1.4, maks 4 baris, ellipsis.
  - Deskripsi dibungkus `Flexible`: bila font sistem diperbesar
    ekstrem, deskripsi mengalah (terpotong rapi) daripada Column
    overflow dan merusak layout. Di skala normal semuanya muat.
- `lib/features/customer/customer_home_page.dart`: grid dipakai
  kartu bersama; padding grid 20 -> 16; jarak antar kartu
  12 -> 10; `childAspectRatio` 0.85 -> 0.72 (kartu lebih tinggi,
  ada ruang untuk font sistem yang diperbesar).
- Catatan debugging (jujur): font default test Flutter jauh
  lebih lebar dari font HP, jadi test awal gagal palsu. Test
  memakai DejaVuSans asli untuk metrik realistis. Dua temuan
  nyata dari test itu, bukan dari menebak:
  - Judul 15px masih memotong "Sewa Kebutuhan Harian" (DejaVu
    lebar) — diturunkan ke 14px.
  - Font sistem 1.3x membuat Column overflow 11px — diperbaiki
    dengan `Flexible` pada deskripsi, bukan dengan melemahkan
    test.

### 3. Layar lain disurvei
- 10 file memakai `TextOverflow.ellipsis` (daftar layanan,
  Kontrakan, chat, pesanan, admin, dll). Semuanya pola standar
  baris daftar — pratinjau 1-2 baris yang konten lengkapnya
  tinggal satu ketukan (detail layanan, detail pesanan, utas
  chat). Bukan cacat sekelas kartu Beranda, jadi tidak diubah.
  Dicatat di sini sebagai temuan survei, bukan pekerjaan
  tertunda.

## Files changed

- `lib/widgets/guarantee_banner.dart`: kalimat kedua dihapus.
- `lib/widgets/beranda_category_card.dart` (baru): kartu kategori
  bersama.
- `lib/features/customer/customer_home_page.dart`: pakai kartu
  bersama + grid dipoles.
- `test/beranda_category_card_test.dart` (baru) — 5 test widget:
  judul+deskripsi terpanjang tampil penuh, kasus screenshot Riki
  tampil penuh, kartu Kontrakan tampil penuh, font sistem 1.3x
  (judul penuh + tidak overflow), ketuk kartu memanggil onTap.
  Viewport 360x640, font DejaVuSans, cek
  `RenderParagraph.didExceedMaxLines` (ellipsis tidak menghapus
  string dari data widget, jadi `find.text` saja tidak cukup).
- `test/contrast_guarantee_test.dart`: diperbarui dari dua teks
  banner menjadi satu; golden light + dark dibuat ulang.
- `test/goldens/guarantee_banner_light.png`,
  `test/goldens/guarantee_banner_dark.png`: golden baru.
- `docs/PHASE-30-laporan.md` (baru) — laporan ini.
- Commit kode: `df11842`. Commit laporan: lihat "Release".

## Build + APK verification

- `flutter test`: 208/208 lulus (203 baseline Phase 28 + 5 test
  kartu baru).
- `flutter analyze --no-fatal-infos`: 0 error, 0 warning (156
  info — semuanya info gaya yang sudah ada sebelumnya, termasuk
  `deprecated_member_use` material.dart di seluruh codebase).
- Secret-scan pada diff: bersih.
- GitHub Actions run #48656065174 untuk commit `df11842`:
  SUCCEEDED dalam 9m11s (Analyze lulus, Tests lulus, keystore
  lulus, kedua APK dibangun dan diunggah).
- Verifikasi independen dari artifact Actions, sebelum
  mengganti Release:

| APK | Size | SHA-256 | Package | Label |
| --- | ---: | --- | --- | --- |
| SEWAAN (consumer) | 62,982,518 | 25c83ea158b42fa017aace75a6224a42c9ea8c9b81de1a6ed0fdca0fc8a7483f | com.example.sewaan | SEWAAN |
| SEWAAN MITRA (partner) | 63,039,958 | a0a47ff5789444ebbb7a4dc680f4da9b7b95d7849568732d8ae697a8abfd2e9d | com.example.sewaan.mitra | SEWAAN MITRA |

- `libapp.so` BERBEDA dari Phase 28 di kedua flavor
  (konsumen `88112a69…` vs `e1783338…`, mitra `6708cffd…` vs
  `abac09bd…`). Kedua `libapp.so` juga berbeda satu sama lain —
  entry point tidak tertukar.
- Kedua APK punya izin INTERNET, POST_NOTIFICATIONS, VIBRATE,
  dan ACCESS_NOTIFICATION_POLICY.
- Sidik jari sertifikat tanda tangan KEDUA APK SAMA:
  `5A:D9:35:68:6D:68:6D:1D:C1:DF:BB:43:3E:D9:19:11:F6:84:83:FD:63:AA:68:CD:B4:3D:C6:FD:6D:02:6B:11`
  (subject `C=ID, O=SEWAAN, OU=SEWAAN, CN=SEWAAN`) — sama dengan
  keystore tetap. Update dari APK Phase 28 bisa langsung menimpa
  tanpa uninstall.
- Catatan proses: percobaan pertama mengganti Release memakai
  sintaks `file#nama` pada `gh release upload` tidak mengganti
  nama file — dua aset bernama salah sempat terunggah. Keduanya
  dihapus, lalu APK diunggah ulang dengan nama file yang benar.
  Release akhir berisi tepat dua aset dengan nama dan ukuran
  yang benar (diperiksa dengan `gh release view`).

## Release

- Aset Release `v0.1-sewaan` diganti dengan kedua APK
  terverifikasi ini (nama file tidak berubah).
- Tautan stabil terverifikasi TANPA login: keduanya terunduh,
  ukuran + SHA-256 sama persis dengan APK terverifikasi.
  - https://github.com/mencedel51-spec/sewaan-app/releases/download/v0.1-sewaan/sewaan-konsumen.apk
  - https://github.com/mencedel51-spec/sewaan-app/releases/download/v0.1-sewaan/sewaan-mitra.apk
- TIDAK ADA migrasi di ronde ini (hanya perubahan tampilan).

## Keterbatasan yang masih diketahui

- Perbaikan diverifikasi lewat test + verifikasi APK — BUKAN
  lewat uji live di perangkat. Uji live yang masih menunggu Riki
  (dengan APK ini):
  1. Buka Beranda pelanggan (terang + gelap): semua nama dan
     deskripsi kategori terbaca penuh, termasuk "Sewa Kebutuhan
     Harian" dan "Sewa Teknisi & Perbaikan".
  2. Kartu garansi hanya menampilkan "Garansi 7 hari — kerjaan
     kurang beres? Diperbaiki gratis." — tanpa kalimat lapor.
  3. Bila font sistem HP diperbesar, kartu tidak rusak
     (deskripsi boleh memendek, judul tetap utuh).
- Kontras kartu garansi + kategori lolos terang + gelap di test
  (sweep kontras Phase 30: rasio terendah 5.82).

## Next

- RONDE OJOL (dengan hitung mundur) — keputusan Riki 04:39 WIB:
  dibangun setelah Phase 30, sebelum Info Pelanggan. Kode parkir
  `a24a4a6` mencakup getar langsung + ongoing + aksi Terima/Tolak
  + ulang 30 detik + full-screen; hitung mundur 30 detik (bukan
  auto-tolak) masih harus ditambah. Pendekatan: full-screen
  intent -> layar "pesanan masuk" Flutter.
- Mode Lokasi — TIDAK DIKERJAKAN. Perintah 04:59 WIB dibatalkan
  Riki 05:00 WIB: gambar Urut/Pijit itu referensi video rekrut
  tukang urut, bukan permintaan fitur. Mode Lokasi tetap TERKUNCI
  9 Des dan belum dibangun; masuk antrean hanya bila Riki
  sendiri memerintahkan.
- Info Pelanggan untuk Mitra — MASIH MENUNGGU pilihan cakupan
  Riki (kartu di detail / riwayat pelanggan / keduanya). Jangan
  dibangun sebelum Riki memilih.
- Sesudah itu: Urutkan Mitra → Radius Layanan → Tombol Darurat
  Mitra.
