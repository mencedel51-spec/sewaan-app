# PHASE-32 — Info Pelanggan untuk Mitra (SEWAAN)

## Summary

- Perintah Riki (11 Des 07:44 WIB): "Lanjut ke antrean".
- Kuncian Riki 9 Des 2026, 08:35 WIB (poin 9): sebelum menerima
  pesanan, mitra melihat nama pelanggan, jumlah pesanan selesai
  pelanggan itu, dan apakah pelanggan baru — TANPA data pribadi
  (tanpa nomor HP, email, atau alamat lengkap di luar yang sudah
  ada di pesanan).
- Keputusan cakupan (Riki belum memilih antara kartu / riwayat /
  keduanya setelah ditanya dua kali, lalu memerintahkan antrean
  lanjut): dibangun **(a) dulu — kartu info di detail pesanan
  mitra DAN di layar "pesanan masuk" Phase 31**, karena itulah
  inti kunciannya ("sebelum menerima"). Riwayat pelanggan (b)
  TIDAK masuk ronde ini; hanya ditambahkan bila Riki
  memerintahkan.

## Perbaikan

### 1. Kartu Info Pelanggan (baru)
- `lib/widgets/customer_info_card.dart` — dipakai di dua tempat:
  detail pesanan mitra (di atas Jadwal, sebelum tombol
  Terima/Tolak) dan layar "pesanan masuk" (di antara kartu hijau
  dan tombol TOLAK/TERIMA, lewat slot `customerInfo` baru di
  `IncomingOrderCard`).
- Isi: label "Pelanggan", nama pelanggan, jumlah pesanan selesai
  di SEWAAN ("3 pesanan selesai di SEWAAN."), dan chip
  "Pelanggan baru" (kuning) bila belum ada pesanan selesai.
- Bila data belum termuat: "Memuat info pelanggan…" + spinner.
  Bila gagal: "Info pelanggan belum bisa dimuat." — TIDAK PERNAH
  angka palsu.
- Warna eksplisit (pola kartu garansi): latar mint muda +
  teks charcoal, SAMA di mode terang dan gelap; kontras diuji
  di kedua mode (nama, keterangan, chip baru, ikon orang putih
  di lingkaran emerald — semuanya >= 4.5).

### 2. RPC hitung pesanan selesai (migrasi 0029 — BARU)
- `supabase/migrations/0029_customer_completed_orders_count.sql`:
  `public.customer_completed_orders_count(p_customer_id)`
  SECURITY DEFINER, mengembalikan SATU angka: jumlah pesanan
  `status = 'completed'` pelanggan itu di seluruh SEWAAN.
- Kenapa tidak hitung langsung dari aplikasi: kebijakan RLS
  `bookings_select` (migrasi 0002) hanya mengizinkan mitra
  melihat pesanan yang partner_id-nya = mitra itu sendiri.
  Hitungan langsung dari klien karena itu hanya menghitung
  pesanan selesai DENGAN MITRA INI — pelanggan yang sudah 10x
  selesai dengan mitra lain akan salah tampil sebagai
  "Pelanggan baru". Itu menyesatkan untuk tujuan fitur ini
  (menilai apakah pelanggan sudah mapan di SEWAAN atau akun
  baru — bagian dari anti-pesanan-palsu).
- Guard privasi (prinsip migrasi 0018): hanya yang berhak yang
  boleh menghitung — mitra yang pernah/sedang punya pesanan
  dengan pelanggan ini, pelanggan itu sendiri, atau admin.
  Selain itu RPC MENOLAK (bukan mengembalikan 0, supaya tidak
  salah tampil sebagai "Pelanggan baru").
- Pola function mengikuti 0027 (plpgsql, security definer,
  `set search_path = ''`, nama skema eksplisit). Tidak ada
  tabel/kolom baru; tidak ada perubahan RLS.
- Repository: `PartnerRepository.customerCompletedOrdersCount`
  memanggil RPC ini; gagal -> Fail -> kartu menampilkan
  "belum bisa dimuat".
- **Migrasi 0029 BELUM DI-CLOUD.** Riki harus menjalankan
  `bash supabase/run-push-0029.sh` di Termux (script baru,
  pola yang sama seperti 0028). Sebelum itu, kartu
  menampilkan "Info pelanggan belum bisa dimuat." (bukan angka
  palsu) — semua fungsi aplikasi lain tetap jalan.
- Riwayat pelanggan (cakupan b) TIDAK dibangun di ronde ini.

## Files changed

- `lib/widgets/customer_info_card.dart` (baru): kartu + label
  `customerCompletedOrdersLabel` + 3 state (memuat / gagal /
  dimuat).
- `lib/data/repositories/partner_repository.dart`:
  `customerCompletedOrdersCount` (RPC 0029).
- `lib/features/partner/partner_booking_detail_page.dart`:
  `_Loaded` + `_load` (hitung pesanan selesai, gagal tidak
  memblokir halaman) + kartu di `_detailView`.
- `lib/features/partner/incoming_order_page.dart`: slot
  `customerInfo` di `IncomingOrderCard` + `_Loaded`/`_load` +
  kartu di halaman.
- `supabase/migrations/0029_customer_completed_orders_count.sql`
  (baru).
- `supabase/run-push-0029.sh` (baru).
- `test/customer_info_card_test.dart` (baru) — 13 test: label,
  4 state kartu, overflow nama panjang di 360px, kontras terang
  + gelap, migrasi 0029 (5 assert pola SQL).
- `test/incoming_order_page_test.dart`: +1 test — slot info
  tampil di ATAS tombol TOLAK/TERIMA (posisi vertikal
  diperiksa, bukan sekadar ada).
- `docs/PHASE-32-laporan.md` (baru) — laporan ini.
- Commit kode: `b817ec5`. Commit laporan: lihat "Release".

## Build + APK verification

- `flutter test`: 257/257 lulus (244 dasar Phase 31 + 13 test
  baru).
- `flutter analyze --no-fatal-infos`: 0 error, 0 warning (161
  info — semuanya info gaya yang sudah ada sebelumnya).
- Secret-scan pada diff: bersih.
- GitHub Actions run #48684821640 untuk commit `b817ec5`:
  SUCCEEDED dalam 7m53s (Analyze lulus, Tests lulus, keystore
  lulus, kedua APK dibangun dan diunggah). Kesimpulan run
  diperiksa langsung (`gh run view`: success, headSha b817ec5).
- Verifikasi independen dari artifact Actions, sebelum
  mengganti Release:

| APK | Size | SHA-256 | Package | Label |
| --- | ---: | --- | --- | --- |
| SEWAAN (consumer) | 63,097,826 | a5c68235f972535a5ec81136d2e6f6189490a74694b2dff2964660190417fa11 | com.example.sewaan | SEWAAN |
| SEWAAN MITRA (partner) | 63,073,342 | c07e1907f5ce751c6aeb6b705c522f1f919b9d5764206c509932eeee5c2b2f62 | com.example.sewaan.mitra | SEWAAN MITRA |

- `libapp.so` BERBEDA dari Phase 31 di kedua flavor
  (konsumen `e4232548…` vs `906caf91…`, mitra `0095e530…` vs
  `4dc72388…`). Kedua `libapp.so` juga berbeda satu sama lain —
  entry point tidak tertukar.
- Catatan: ukuran total APK mitra (63.073.342) kebetulan SAMA
  persis dengan Phase 31 — yang berubah adalah isinya (SHA-256
  APK dan hash `libapp.so` keduanya berbeda), jadi ini build
  baru yang sah, bukan artifact lama yang tertukar.
- Kedua APK punya izin INTERNET, POST_NOTIFICATIONS, VIBRATE,
  dan ACCESS_NOTIFICATION_POLICY.
- Sidik jari sertifikat tanda tangan KEDUA APK SAMA:
  `5A:D9:35:68:6D:68:6D:1D:C1:DF:BB:43:3E:D9:19:11:F6:84:83:FD:63:AA:68:CD:B4:3D:C6:FD:6D:02:6B:11`
  (subject `C=ID, O=SEWAAN, OU=SEWAAN, CN=SEWAAN`) — sama dengan
  keystore tetap. Update dari APK Phase 31 bisa langsung menimpa
  tanpa uninstall.
- Catatan proses: script cek sidik jari (`/tmp/check-sign.py`)
  sempat hilang dari /tmp (tmpfs dibersihkan) — ditulis ulang
  dan DISIMPAN di `~/workspace/tools/check-apk-sign.py` supaya
  tidak hilang lagi.

## Release

- Aset Release `v0.1-sewaan` diganti dengan kedua APK
  terverifikasi ini (nama file tidak berubah; diunggah dengan
  nama file yang benar — pelajaran Phase 30).
- Tautan stabil terverifikasi TANPA login: keduanya terunduh,
  ukuran + SHA-256 sama persis dengan APK terverifikasi.
  - https://github.com/mencedel51-spec/sewaan-app/releases/download/v0.1-sewaan/sewaan-konsumen.apk
  - https://github.com/mencedel51-spec/sewaan-app/releases/download/v0.1-sewaan/sewaan-mitra.apk
- Catatan: tautan stabil ini akan diganti lagi oleh Phase 33
  (sudah dikode, commit `885129a`) — laporan ini mendokumentasi
  APK Phase 32 pada saat diverifikasi.

## Keterbatasan yang masih diketahui

- Perbaikan diverifikasi lewat test + verifikasi APK — BUKAN
  lewat uji live di perangkat. Uji live yang masih menunggu
  Riki (setelah migrasi 0029 di-push DAN APK ini terpasang):
  1. Buat pesanan dari pelanggan yang sudah punya pesanan
     selesai -> kartu di detail mitra + layar pesanan masuk
     menampilkan nama + "N pesanan selesai di SEWAAN."
  2. Buat pesanan dari pelanggan yang belum pernah selesai ->
     chip "Pelanggan baru" + "Belum ada pesanan selesai di
     SEWAAN."
  3. Sebelum migrasi 0029 di-push: kartu menampilkan "Info
     pelanggan belum bisa dimuat." dan pesanan tetap bisa
     diterima/ditolak seperti biasa.
- Uji live ojol (Phase 31) masih menunggu Riki: HP mitra mode
  senyap — bunyi + getar keras, notifikasi ongoing, layar
  pesanan masuk + hitung mundur, ulang 30 detik, bukan
  auto-tolak.

## Next

- Phase 33 — Urutkan Mitra: SUDAH DIKODE (commit `885129a`,
  test 270/270, analyze 0/0) — Termurah / Terdekat / Rating
  Tertinggi di detail layanan. Build dipicu setelah ronde ini.
- Sesudah itu: Phase 34 Radius Layanan Mitra → Phase 35
  Tombol Darurat Mitra.
- Mode Lokasi TIDAK DIKERJAKAN (perintah 04:59 WIB dibatalkan
  Riki 05:00 WIB). Pendaftaran nomor HP DITOLAK Riki 11 Des
  07:43 WIB — jangan dibangun.
