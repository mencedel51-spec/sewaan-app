# SEWAAN — LAPORAN PHASE 3: Setup Backend & Database

**Tanggal:** 5 Desember 2026
**Status:** SELESAI (scaffold + migrasi teruji lokal)
**Acuan:** `SEWAAN-PHASE-01-Arsitektur-dan-Dokumentasi-Teknis.md` (Revisi v1.1)
+ `SEWAAN-ZERO-BUDGET-POLICY.md` (5 Des 2026, 16:20 WIB)
**Repo:** `sewaan-app/` (di bawah goal SEWAAN product development)
**Versi terkunci:** Flutter 3.50.2 / Dart 3.14.0, Supabase + PostgreSQL 17
(target), `supabase_flutter` ^2.9.0, `flutter_map` (OSM), local notifications.

---

## 1. Status pengerjaan

**PHASE 3 SELESAI** sebagai scaffold backend + database yang sudah
diuji live di PostgreSQL lokal.

Yang sudah ada dan teruji: 6 migrasi (0001–0006), seed 11 kategori,
8 Edge Function (lolos `deno check`), kerangka Flutter lengkap
(`main.dart`, `theme.dart` brand, router, core, 5 model, 3 repository,
9 fitur, widget logo resmi), README, harness uji lokal, dan repo Git
lokal (commit awal).

Yang BELUM: eksekusi live ke Supabase Cloud, deploy Edge Function,
dan `flutter build` — semuanya menunggu K-1 (akun Supabase Riki).
Tidak ada akun layanan yang dibuat sendiri; tidak ada kredensial
asli/palsu yang dipakai.

---

## 2. Fitur selesai

| # | Fitur | Bukti |
|---|---|---|
| 1 | Migrasi 0001 — 18 tabel + 7 enum + trigger `updated_at` | `supabase/migrations/0001_init.sql`; uji struktur: 20 tabel |
| 2 | Migrasi 0002 — RLS di 20 tabel + 47 policy (public) + guard trigger | `0002_rls.sql`; uji RLS 1–3 LOLOS |
| 3 | Migrasi 0003 — `transition_booking()`, `generate_booking_code()`, rating & counter trigger, `auto_cancel_stale_pending()`, `platform_settings` | `0003_booking_machine.sql`; UJI 2–5, 8, 9 LOLOS |
| 4 | Migrasi 0004 — 4 bucket storage + policy | `0004_storage.sql`; 5 bucket terverifikasi (termasuk 0006) |
| 5 | Migrasi 0005 — `partner_payout_accounts` (koreksi C7) | `0005_payout_accounts.sql` |
| 6 | Migrasi 0006 — transfer bank manual: kolom bukti, rekening contoh di `platform_settings`, bucket `payment_proofs`, policy + guard | `0006_manual_payment.sql`; UJI 7 LOLOS |
| 7 | Seed 11 kategori + 10 subkategori contoh | `supabase/seed.sql`; 21 baris terverifikasi |
| 8 | 8 Edge Function TypeScript (Deno) | `supabase/functions/*/index.ts`; `deno check` lolos 8/8 |
| 9 | Kerangka Flutter: main, theme brand, router, core, model, repository, 9 fitur, widget logo final | `lib/` — 33 file Dart (lihat §7) |
| 10 | Logo final dipakai (K-10) | `assets/logo/logo-sewaan-final.jpg` + `SewaanLogo` di splash/login |
| 11 | Peta OSM + `flutter_map` sebagai peta utama | `lib/features/maps/`; tanpa kode Google Maps |
| 12 | Notifikasi lokal + in-app (FCM BELUM AKTIF) | `local_notifications.dart`, `send-notification` (FCM dimatikan) |
| 13 | Harness uji lokal (PG16) + skrip `run_local_tests.sh` | `supabase/tests/` |
| 14 | README + .env.example + .gitignore + config.toml | Repo root |
| 15 | Git lokal di-init + commit awal | `git log` (lihat §7) |

---

## 3. Fitur belum selesai

- Eksekusi `supabase db push` + seed ke project Supabase Riki (K-1).
- Deploy 8 Edge Function + atur Secrets di Dashboard (K-1, K-5).
- `flutter create` platform folders + `flutter pub get` + `flutter build`
  (butuh Flutter 3.50.2 di mesin pengembang — mesin ini tidak punya Flutter).
- Pengujian end-to-end aplikasi (Phase 4–12).
- Unggah bukti transfer di aplikasi (UI tombol disiapkan; logika upload
  ke bucket `payment_proofs` dilengkapi Phase 9).
- Penjadwal `auto_cancel_stale_pending` via pg_cron (fungsi sudah ada;
  jadwal diaktifkan di Dashboard Supabase saat project dibuat).
- Akun GitHub + remote push (K-13); rekening transfer manual asli (K-14).

---

## 4. Hasil pengujian

### 4.1 Live — PostgreSQL 16 lokal (5 Des 2026, ~16:30 WIB)

Perintah: `bash supabase/tests/run_local_tests.sh`
(dibuat ulang `sewaan_test`, migrasi 0001–0006 + seed + uji fungsional + RLS).
Hasil struktur:

| Pemeriksaan | Hasil |
|---|---|
| Tabel public | 20 (18 + `platform_settings` + `partner_payout_accounts`) |
| Tabel dengan RLS aktif | 20 / 20 |
| Policy RLS (skema public) | 47 |
| Policy storage | 17 (total 64) |
| Bucket storage | 5 (`partner_docs`, `avatars`, `category_images`, `service_images`, `payment_proofs`) |
| Kategori seed | 11 induk + 10 subkategori = 21 |
| `platform_settings` | 6 baris (termasuk `manual_bank_accounts` contoh) |
| `transition_booking` / `generate_booking_code` | ada |

Uji fungsional — **semua LOLOS** (20 butir):

| Uji | Hasil |
|---|---|
| UJI 1 — booking dibuat, kode otomatis `SWN-20261205-0001` | LOLOS |
| UJI 2a–2d — `pending→accepted→on_the_way→in_progress→completed` | LOLOS |
| UJI 2e — history 4 baris | LOLOS |
| UJI 2f — commissions terbentuk (rate 0, menunggu K-6) | LOLOS |
| UJI 2g — counter `total_jobs=1`, `total_bookings=1` | LOLOS |
| UJI 2h — notifikasi in-app ≥ 3 | LOLOS |
| UJI 3 — review → `rating_avg=5.00`, `rating_count=1` | LOLOS |
| UJI 4a — pelanggan `pending→completed` langsung DITOLAK | LOLOS |
| UJI 4b — mitra membatalkan DITOLAK | LOLOS |
| UJI 4c — status tetap `pending` setelah 2x ilegal | LOLOS |
| UJI 5 — update status langsung DITOLAK guard trigger | LOLOS |
| UJI 6 — duplikat `idempotency_key` DITOLAK (unique violation) | LOLOS |
| UJI 7a — payment transfer manual terbentuk | LOLOS |
| UJI 7b — lampir bukti diizinkan | LOLOS |
| UJI 7c — klien ubah status jadi `paid` DITOLAK | LOLOS |
| UJI 8 — `auto_cancel_stale_pending` membatalkan 1 booking | LOLOS |
| UJI 9 — format kode `SWN-YYYYMMDD-XXXX` | LOLOS |
| RLS 1 — pelanggan hanya melihat booking miliknya | LOLOS |
| RLS 2 — policy `partner_documents_select` ada | LOLOS |
| RLS 3 — insert booking atas nama orang lain DITOLAK RLS | LOLOS |

### 4.2 Statis (5 Des 2026)

| Pemeriksaan | Hasil |
|---|---|
| `service_role` di `lib/` | 0 kemunculan |
| `google_maps` / `firebase` di `lib/` + `pubspec.yaml` | hanya komentar "BELUM AKTIF" |
| Pola key asli/palsu (`xnd_*`, `sk_live`, JWT) di repo | 0 |
| File `.env` di repo | tidak ada |
| Nomor rekening di repo | hanya CONTOH (`0000000000`, `1111111111`) |
| `deno check` 8 Edge Function | lolos 8/8 (Deno 2.9.8) |

### 4.3 Yang TIDAK sempat diuji (jujur)

- **Supabase Cloud** (migrasi, RLS, Storage, Auth, Edge Function di cloud):
  belum — menunggu K-1. Uji lokal memakai PostgreSQL 16 + stub
  `auth`/`storage`; Supabase memakai PostgreSQL 17. Tidak ada sintaks
  khusus PG17 di migrasi, tetapi `supabase db push` + uji ulang tetap
  wajib sebelum Phase 4 dinyatakan selesai.
- **Flutter build / analisis Dart** (`flutter analyze`, `flutter test`):
  belum — mesin ini tidak punya Flutter/Dart. Kerangka Dart ditulis
  mengikuti API `supabase_flutter` 2.x / `flutter_map` 8.x /
  `go_router` 15.x / Riverpod 2.x; verifikasi kompilasi dilakukan saat
  `flutter pub get` + `flutter analyze` di mesin pengembang.
- **Panggilan HTTP Xendit Sandbox**: belum — butuh key sandbox (K-5).
  Alur invoice/webhook/refund/disbursement ditulis lengkap, tetapi
  eksekusi nyatanya menunggu key sandbox + project Supabase.
- **Webhook end-to-end**: belum — menunggu deploy function + key.
- **FCM push**: tidak diuji — BELUM AKTIF sesuai kebijakan.

---

## 5. Bug yang ditemukan

| # | Bug / masalah | Status |
|---|---|---|
| 1 | UJI 8 sempat dilaporkan GAGAL pada run pertama | **Bukan bug fungsi** — artefak skrip uji: status diperiksa dalam ekspresi yang sama dengan pemanggilan fungsi (urutan evaluasi SQL tidak dijamin). Verifikasi manual: booking sudah `cancelled` + history tercatat. Skrip diperbaiki (panggil dulu dalam blok DO, baru periksa) dan run kedua **LOLOS**. |
| 2 | `apt-get install postgresql-16` sempat gagal ("Unable to locate package") | **Bukan bug repo** — daftar paket apt belum lengkap; setelah `apt-get update` penuh, PostgreSQL 16 terinstal dan cluster online. |
| 3 | Repo PGDG (PostgreSQL official) sempat ditambahkan tetapi key GPG tidak terverifikasi | Dibatalkan — repo dihapus; PostgreSQL 16 dari Ubuntu sudah cukup untuk pengujian lokal. |

Tidak ada bug fungsional yang tersisa di migrasi / function / kerangka
yang sudah diuji.

---

## 6. Perbaikan yang dilakukan (koreksi atas Phase 1 — dicatat)

| Kode | Temuan | Perbaikan |
|---|---|---|
| C1 | DDL Phase 1 memakai extension `postgis` (opsional) | Dihapus dari 0001; v1 memakai lat/lng + Haversine |
| C2 | Phase 1 §2.6 menulis `fcm_token` "di tabel notifications" | Klarifikasi: kolom ada di `users`; tanpa perubahan skema |
| C3 | Phase 1 §6.3 menyebut "tabel konfigurasi admin" yang tidak ada di DDL | Ditambah `platform_settings` (0003) + nilai awal (komisi 0%) |
| C4 | `bookings.booking_code` NOT NULL tanpa default | Trigger BEFORE INSERT isi kode otomatis (0003) |
| C5 | "Semua tabel punya updated_at" (Phase 1 §4.1) | Klarifikasi: tabel append-only memang tidak punya |
| C6 | `partner_services` "via view" (§4.5) | Diwujudkan sebagai policy EXISTS (tanpa view tambahan) |
| C7 | DDL tidak punya tempat menyimpan rekening mitra, padahal §6.3 wajibkan Disbursement | Ditambah `partner_payout_accounts` (0005) |
| B3 | **Temuan audit 5 Des 16:26 — transfer bank manual belum ada** | Ditambah migrasi 0006 + Edge Function `confirm-manual-payment` + halaman `manual_transfer_page.dart` + instruksi rekening contoh di `platform_settings` |
| — | Audit B6/B7/B8 (lib kosong, README/laporan belum ada, 5 function belum dibuat) | **Sudah tidak berlaku saat laporan ini ditulis**: `lib/` berisi `main.dart` + `theme.dart` + 33 file Dart; README + laporan ini ada; kedelapan function ada dan lolos `deno check`. Audit 16:26 jalan sebelum penulisan selesai. |
| B4 | Git belum di-init | Repo di-init + commit awal (lokal; push menunggu K-13) |

---

## 7. File dan struktur proyek

Repo: `sewaan-app/` — 60+ file. Ringkas (lengkap di `README.md` §3):

```
sewaan-app/
├── README.md, .env.example, .gitignore, pubspec.yaml, analysis_options.yaml
├── assets/logo/logo-sewaan-final.jpg (+ README.md)
├── lib/ (main.dart, app/, core/, data/models|repositories, features/ x9, widgets/)
├── supabase/
│   ├── config.toml, seed.sql
│   ├── migrations/0001_init.sql … 0006_manual_payment.sql
│   ├── functions/ (8 function + _shared/)
│   └── tests/ (setup_stubs.sql, test_functional.sql, test_rls.sql, run_local_tests.sh)
└── docs/PHASE-03-laporan.md (file ini)
```

File kunci Phase 3:

- [SEWAAN Phase 3 — Laporan](sandbox://workspace/goals/sewaan-product-development/sewaan-app/docs/PHASE-03-laporan.md)
- [SEWAAN — README repo](sandbox://workspace/goals/sewaan-product-development/sewaan-app/README.md)
- [Migrasi 0001 — Skema awal](sandbox://workspace/goals/sewaan-product-development/sewaan-app/supabase/migrations/0001_init.sql)
- [Migrasi 0003 — State machine](sandbox://workspace/goals/sewaan-product-development/sewaan-app/supabase/migrations/0003_booking_machine.sql)

Git lokal: `git init` + commit awal "SEWAAN Phase 3: backend + database
scaffold" (remote BELUM ditambahkan — menunggu K-13).

---

## 8. Kebutuhan konfigurasi dari pemilik

### 8.1 Kebutuhan yang tersisa (diperbarui — tanpa kartu/billing)

| # | Kebutuhan | Untuk | Status |
|---|---|---|---|
| K-1 | Akun + project Supabase Free Riki | Phase 3 (push) + 4 | ⏳ Menunggu Riki |
| K-2 | Akun Firebase — **TIDAK LAGI DIMINTA sekarang** (FCM BELUM AKTIF) | Nanti, bila push diaktifkan | Ditunda |
| K-3 | Akun Google Cloud + billing — **DIBATALKAN** (peta OSM) | — | Dibatalkan |
| K-4 | Keputusan gateway final | Phase 9 | ⏳ Menunggu Riki (Xendit sandbox sudah dirancang) |
| K-5 | Akun Xendit Sandbox (key `xnd_development_...`) | Phase 9 (uji) | ⏳ Menunggu Riki |
| K-6 | Besaran komisi awal (%) + biaya layanan + minimal pencairan | Phase 7–9 | ⏳ Menunggu Riki (saat ini 0%) |
| K-7 | Wilayah uji coba terbatas | Phase 15 | ⏳ Menunggu Riki |
| K-8 | Nomor bantuan / WA + email pengaduan | Phase 5 | ⏳ Menunggu Riki |
| K-9 | Dokumen legal usaha (untuk aktivasi produksi gateway) | Phase 9 (produksi) | ⏳ Menunggu Riki |
| K-10 | Logo final | — | ✅ SELESAI 5 Des 16:18 WIB (S gradasi + kepala cewek/cowok) |
| K-11 | Akun Google Play Developer — **TIDAK DIMINTA sekarang** (sideload) | Nanti | Ditunda |
| K-12 | Persetujuan OTP SMS/WA — **TIDAK DIMINTA** (email + password) | — | Dibatalkan (Rp0) |
| K-13 | **(BARU)** Akun GitHub Riki + nama repo | Push repo | ⏳ Menunggu Riki |
| K-14 | **(BARU)** Rekening bank tujuan transfer manual (bank + nomor + nama pemilik) | Phase 9 | ⏳ Menunggu Riki |

Yang tersisa untuk lanjut: **hanya akun gratis** (Supabase, GitHub,
Cloudflare). Tidak ada permintaan kartu/billing/domain/Play Store.

---

## 9. Kepatuhan Zero Budget

Kebijakan Zero Budget (5 Des 2026, 16:20 WIB) diterapkan penuh:

| Layanan | Dipakai | Kuota gratis (per 5 Des 2026) | Status |
|---|---|---|---|
| Supabase Free | Backend + DB + Auth + Storage + Edge Functions | 2 project; DB 500 MB; storage 1 GB; egress 5 GB; 50.000 MAU; 500.000 Edge Function/bulan; log 1 hari | Dipakai (rancangan); project Riki belum dibuat (K-1) |
| GitHub Free | Version control | Repo tanpa batas; Actions 2.000 menit/bulan | Repo lokal siap; remote menunggu K-13 |
| Cloudflare Pages Free | Hosting web | 500 build/bulan; bandwidth statis tanpa batas | Langkah deploy didokumentasikan (README §10) |
| OpenStreetMap + `flutter_map` | Peta utama | Gratis + atribusi + User-Agent + cache 7 hari | Dipakai; Google Maps BELUM AKTIF |
| Local notifications + in-app | Notifikasi | Gratis, tanpa server | Dipakai; FCM BELUM AKTIF |
| Tunai + transfer manual | Pembayaran nyata | Gratis | Dipakai; satu-satunya transaksi nyata |
| Xendit Sandbox | Simulasi pembayaran online | Gratis (pengujian) | Dirancang; key produksi DITOLAK function |
| Flutter build manual | APK sideload | Gratis | Didokumentasikan (README §11) |

**Pengganti hal berbayar:**
- PITR/backup otomatis → backup manual `pg_dump` berkala + prosedur
  restore (README §9). Project Free pause setelah 1 minggu tidak aktif
  → aktifkan ulang manual sebelum demo/pengujian.
- Domain → subdomain gratis `*.pages.dev`.
- Play Store → APK sideload.

### Tidak bisa dipenuhi dengan Rp0 (transparan)

1. **Play Store** — butuh akun developer $25 sekali bayar. Sampai ada
   anggaran: APK sideload.
2. **Domain sendiri** — butuh pembelian. Sampai ada: `*.pages.dev`.
3. **Backup otomatis + PITR** — tidak ada di Free. Mitigasi: backup
   manual + uji restore (README §9).
4. **Peta skala publik besar via tile OSM langsung** — butuh izin /
   penyedia tile lain. Uji coba terbatas: aman.
5. **Pembayaran online nyata + pencairan otomatis** — butuh akun
   produksi gateway + dokumen legal. Sampai ada: tunai + transfer
   manual (nyata) + sandbox (simulasi).
6. **Project Supabase yang tidak pernah pause** — Free pause setelah
   1 minggu tanpa aktivitas. Mitigasi: aktivitas berkala / aktifkan
   ulang manual.
7. **SMS/OTP** — butuh penyedia SMS berbayar. Sampai ada: email +
   password (Supabase Auth).

---

## 10. Langkah selanjutnya

1. **Riki:** buat akun Supabase Free + project (K-1) dan beri tahu
   project-ref; buat akun GitHub + nama repo (K-13); isi rekening
   transfer manual asli (K-14).
2. Setelah K-1: `supabase link` → `supabase db push` → seed →
   deploy 8 function → atur Secrets → jalankan ulang harness uji
   terhadap project (bukan hanya lokal).
3. Lanjut **PHASE 4: Autentikasi & manajemen akun** (isi penuh
   `AuthService`, guard peran di router, pendaftaran mitra).
4. **PHASE 2** (prototipe UI/UX, agen terpisah) tetap berjalan paralel;
   hasil akhirnya digabungkan ke `lib/features/` tanpa mengubah
   arsitektur backend ini.

---

*Phase 3 selesai sebagai fondasi yang teruji. Klaim di laporan ini
hanya mencakup yang benar-benar dijalankan dan tercatat di atas —
yang belum diuji ditulis sebagai belum diuji (lihat §4.3).*
