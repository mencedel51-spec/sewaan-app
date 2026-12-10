# PHASE-16 — Sewa Kontrakan (SEWAAN)

## Summary

- Kontrakan adalah kategori RENTAL pertama SEWAAN (bukan jasa):
  pelanggan memilih kontrakan di menu, membayar dulu lewat aplikasi
  TANPA tunai, SEWAAN menahan dana sebagai escrow sampai survei/deal
  selesai, lalu admin meneruskan dana ke pemilik secara manual dipotong
  biaya layanan.
- Pelanggan (SEWAAN): kartu "Sewa Kontrakan" di posisi pertama grid
  Beranda → daftar kontrakan aktif (foto, harga, siap disurvei) →
  detail (foto, deskripsi, harga, alamat) → pilih alur "Survei dulu"
  atau "Bayar langsung" → order → halaman bayar transfer manual
  (rekening platform_settings, sama seperti transfer manual pesanan
  jasa) → "Saya Sudah Transfer". Halaman "Pesanan Kontrakan Saya":
  bayar/batalkan (menunggu_bayar), "Saya cocok, deal" / "Survei
  tidak cocok" (menunggu_survei). Panduan "Cara Sewa Kontrakan" di
  dalam aplikasi.
- Pemilik (SEWAAN MITRA): "Kontrakan Saya" — pasang listing (foto
  maksimal 6, deskripsi lengkap, harga per bulan/tahun, alamat, siap
  disurvei), ubah, nonaktifkan bila sudah terisi, hapus. "Pesanan
  Kontrakan" — tampilan baca saja untuk order masuk ke listingnya.
  Panduan "Panduan Mitra Kontrakan" di dalam aplikasi.
- Admin: halaman "Kontrakan" — konfirmasi pembayaran (survei →
  menunggu_survei, langsung → deal), tandai refund penuh selesai,
  tandai dana diteruskan (dengan catatan/bukti transfer). Daftar
  listing untuk pengawasan.
- Biaya layanan (DIKUNCI Riki 9 Des 02:07 WIB): dipotong dari PEMILIK,
  hanya pada deal pertama lewat SEWAAN, hanya bila deal terjadi.
  s.d. Rp500.000 → Rp20.000; Rp500.001–Rp1.000.000 → Rp30.000;
  di atas Rp1.000.000 → Rp50.000. Contoh panduan: sewa Rp750.000 →
  pemilik terima Rp720.000. Penyewa membayar harga sewa saja.
- TANPA deposit di v1. SEWAAN hanya wadah (perantara + escrow +
  putusan refund), BUKAN penjamin kerusakan.
- Status order HANYA berubah lewat fungsi database
  `kontrakan_transition()` (SECURITY DEFINER, pola transition_booking
  migrasi 0003). TIDAK ADA kebijakan UPDATE langsung pada
  kontrakan_orders: klien tidak bisa mengubah status sendiri. RLS
  SELECT membatasi baris ke penyewa pemilik, pemilik listing, dan
  admin. Listing hanya bisa dipasang mitra TERVERIFIKASI (dicek RLS).
- Isi kedua halaman panduan diambil dari kedua PDF yang dibuat
  10 Des 18:11 WIB (panduan mitra + panduan pelanggan).

## Files changed

- `supabase/migrations/0022_kontrakan.sql` (baru) + script
  `supabase/run-push-0022-kontrakan.sh` (baru):
  tabel `kontrakan_listings` (owner = partner_profiles.id, title,
  description, price, price_period bulan/tahun, address, photos
  text[], survey_ready, is_active) + `kontrakan_orders`
  (order_code KTN-YYYYMMDD-XXXX, rent_amount/service_fee/owner_amount
  snapshot, flow survey/direct, 8 status, transfer_claimed_at,
  paid_at, refunded_at, payout_at, payout_note) + fungsi
  `kontrakan_transition()` + bucket publik `kontrakan_photos`
  (tulis hanya ke folder pengguna sendiri). Tidak ada perubahan
  pada tabel lama.
- `lib/features/kontrakan/kontrakan_fee.dart` (baru) — logika murni
  fee berjenjang + bagian pemilik.
- `lib/features/kontrakan/kontrakan_status.dart` (baru) — label
  status/alur, status akhir, aksi penyewa/admin per status.
- `lib/data/models/kontrakan_listing.dart`,
  `lib/data/models/kontrakan_order.dart` (baru).
- `lib/data/repositories/kontrakan_repository.dart` (baru) — listing
  (baca/tulis/unggah foto), order (buat dengan snapshot harga+fee,
  baca per peran, nama pemilik/penyewa untuk admin), transition
  via RPC.
- Halaman pelanggan: `kontrakan_list_page.dart`,
  `kontrakan_detail_page.dart`, `kontrakan_payment_page.dart`,
  `kontrakan_my_orders_page.dart`, `kontrakan_guide_customer_page.dart`.
- Halaman mitra: `kontrakan_my_listings_page.dart`,
  `kontrakan_listing_form_page.dart`, `kontrakan_partner_orders_page.dart`,
  `kontrakan_guide_partner_page.dart`.
- Halaman admin: `lib/features/admin/admin_kontrakan_page.dart`.
- `lib/app/router.dart` — rute /customer/kontrakan*,
  /partner/kontrakan*, /admin/kontrakan. Rute statis diletakkan di
  atas rute `:id` supaya 'panduan'/'pesanan'/'bayar'/'baru' tidak
  tertangkap sebagai id listing.
- `lib/features/customer/customer_home_page.dart` — kartu
  "Sewa Kontrakan" pertama di grid Beranda (dibuat langsung di kode,
  karena kontrakan bukan baris tabel categories).
- `lib/features/partner/partner_home_page.dart` — menu "Kontrakan
  Saya" + "Panduan Mitra Kontrakan".
- `lib/features/admin/admin_dashboard_page.dart` — menu "Kontrakan".
- `test/kontrakan_test.dart` (baru) — 14 test unit murni
  (fee, label, status akhir, aksi penyewa/admin).
- `docs/PHASE-16-laporan.md` (baru) — laporan ini.
- Commit kode: `48fc6a3` (data + fee/status murni) + `c4b9821`
  (halaman + rute). Commit laporan: lihat "Release" di bawah.

## Build + APK verification

- `flutter test`: 102/102 lulus (14 test kontrakan baru).
- `flutter analyze --no-fatal-infos`: 0 error, 0 warning
  (139 info — 125 baseline + 14 info baru, semuanya info-level
  repo-wide seperti deprecation material.dart; 4 warning
  unused-import sempat muncul saat pengerjaan dan SUDAH diperbaiki
  sebelum commit).
- Secret-scan pada diff: bersih.
- GitHub Actions run #48586443649 SUCCEEDED dalam 6m57s untuk
  commit `c4b9821`: Analyze lulus, Tests lulus, "Restore release
  keystore" lulus, kedua APK dibangun dan diunggah.
- Verifikasi independen dari artifact Actions, sebelum
  mengganti Release:

| APK | Size | SHA-256 | Package | Label |
| --- | ---: | --- | --- | --- |
| SEWAAN (consumer) | 62,687,202 | 7505e620be86d9699c09198bfb1bbeeb7acc77421108e9e61910d2449b6a463b | com.example.sewaan | SEWAAN |
| SEWAAN MITRA (partner) | 62,646,330 | 5fb753fb7733e17261975c3c8d266bf11bf858a7ebf1d47124d93db25d032a48 | com.example.sewaan.mitra | SEWAAN MITRA |

- `libapp.so` BERBEDA dari Phase 15 di kedua flavor
  (konsumen `979eef6d…` vs `09dcfff1…`, mitra `695b13e9…` vs
  `d2905faf…`), jadi kode baru masuk ke kedua APK. Kedua
  `libapp.so` juga berbeda satu sama lain — entry point tidak
  tertukar.
- Kedua APK punya izin INTERNET, POST_NOTIFICATIONS, VIBRATE.
- Sidik jari sertifikat tanda tangan KEDUA APK SAMA:
  `5A:D9:35:68:6D:68:6D:1D:C1:DF:BB:43:3E:D9:19:11:F6:84:83:FD:63:AA:68:CD:B4:3D:C6:FD:6D:02:6B:11`
  (subject/issuer `C=ID, O=SEWAAN, OU=SEWAAN, CN=SEWAAN`) —
  sama dengan keystore tetap. Update dari APK Phase 15 bisa
  langsung menimpa tanpa uninstall.

## Release

- Aset Release `v0.1-sewaan` diganti dengan kedua APK
  terverifikasi ini (nama file tidak berubah).
- Tautan stabil terverifikasi TANPA login: keduanya HTTP 200,
  ukuran + SHA-256 sama persis dengan APK terverifikasi.
  - https://github.com/mencedel51-spec/sewaan-app/releases/download/v0.1-sewaan/sewaan-konsumen.apk
  - https://github.com/mencedel51-spec/sewaan-app/releases/download/v0.1-sewaan/sewaan-mitra.apk

## ATTENTION — ENAM migrasi MASIH belum masuk cloud

- Migrasi 0017, 0018, 0019, 0020, 0021, dan **0022 (kontrakan)**
  belum di-push ke cloud. **Tanpa migrasi 0022, menu Sewa Kontrakan
  menampilkan pesan "tidak bisa memuat kontrakan"** (tabel belum
  ada); tanpa 0020 QRIS ditolak RLS; tanpa 0021 pin tidak tersimpan.
- Satu push menerapkan keenamnya sekaligus; Riki menjalankan
  satu perintah dengan kata sandi DB (jalankan SEBELUM memakai
  APK baru):

```sh
./supabase/run-push-0017-saved-address-landmark.sh
```

- Bahkan setelah migrasi masuk, konfirmasi admin QRIS
  ujung-ke-ujung masih menunggu Edge Function
  `confirm-manual-payment` di-deploy.

## Keterbatasan yang masih diketahui

- Kontrakan belum diuji di perangkat (tidak ada pengujian perangkat
  di ronde ini); verifikasi adalah test unit + analyze + build
  Actions + verifikasi APK. Uji alur penuh (pasang listing →
  pesan → bayar → konfirmasi admin → survei → deal → dana
  diteruskan) adalah langkah pertama saat Riki mencoba build ini —
  dan hanya bisa jalan penuh setelah migrasi 0022 di-push.
- Foto kontrakan memakai tile/URL publik; tanpa internet, foto
  tidak tampil. Unggah foto butuh koneksi.
- Pencairan dana ke pemilik sepenuhnya manual oleh admin/Riki
  (dicatat di kolom payout_note); tidak ada transfer otomatis.
- Refund penuh dicatat admin secara manual di aplikasi; transfer
  balik ke penyewa dilakukan admin di luar aplikasi (rekening
  penyewa tidak disimpan v1).

## Next

- Antrean signing → Detail → banner → QRIS → pin → KONTRAKAN
  SELESAI. Item berikutnya menunggu keputusan Riki: sisa antrean
  lama (ETA, Pengingat Penilaian, Foto Depan Rumah, Info Pelanggan
  untuk Mitra, Urutkan Mitra, Radius Layanan, Tombol Darurat Mitra)
  atau GoKin ATM Fase 1 (data) — keduanya belum diprioritaskan ulang
  setelah Kontrakan.
