# SEWAAN — Satu aplikasi, semua kebutuhan.

Marketplace jasa on-demand Indonesia — Android APK + Web Application,
satu codebase Flutter, backend Supabase (PostgreSQL 17).

> **Anggaran: Rp0 (Zero Budget — mengikat, 5 Des 2026).**
> Semua layanan di repo ini gratis: Supabase Free, GitHub Free,
> Cloudflare Pages Free, OpenStreetMap, notifikasi lokal + in-app,
> tunai + transfer manual sebagai pembayaran nyata, Xendit HANYA sandbox
> (simulasi). Yang butuh biaya (Google Maps, FCM, Xendit produksi,
> domain, Play Store) berlabel **BELUM AKTIF** dan tidak dinyalakan.
> Detail: `../files/SEWAAN-ZERO-BUDGET-POLICY.md` (di folder goal) dan
> `docs/PHASE-03-laporan.md` bagian "Kepatuhan Zero Budget".

---

## 1. Status

| Fase | Status |
|---|---|
| Phase 1 — Arsitektur & dokumentasi teknis | SELESAI (5 Des 2026) |
| Phase 2 — Desain UI/UX | Berjalan (prototipe, agen terpisah) |
| **Phase 3 — Backend & database (repo ini)** | **SELESAI (5 Des 2026)** — scaffold + migrasi teruji lokal |
| Phase 4–15 | Belum mulai |

**Yang sudah teruji live (lokal, PostgreSQL 16):** migrasi 0001–0006,
seed 11 kategori, state machine (legal + ilegal ditolak), RLS,
idempotency, transfer manual, auto-cancel, rating & counter.
**Yang belum teruji live:** Supabase Cloud, Edge Functions di cloud,
Flutter build — semuanya menunggu K-1 (akun Supabase Riki).
Lihat `docs/PHASE-03-laporan.md` untuk hasil pengujian yang jujur.

---

## 2. Prasyarat (versi dikunci — Phase 1 §2.1)

| Perkakas | Versi |
|---|---|
| Flutter (stable) | 3.50.2 (Dart 3.14.0) |
| Supabase CLI | ≥ 2.122.0 |
| PostgreSQL (lokal, untuk uji) | 16+ (produksi: 17 via Supabase) |
| Deno (untuk cek Edge Function) | 2.x |
| Node.js | 20+ (opsional, untuk tooling web) |
| Java / Android SDK | Java 17, AGP 9.1.1, Gradle 9.3.1 (untuk build APK) |
| Git | bebas |

Verifikasi:

```bash
flutter --version        # harus: Flutter 3.50.2 • Dart 3.14.0
supabase --version       # harus: >= 2.122.0
psql --version
deno --version
java -version            # harus: 17
```

Bila versi sudah lewat saat setup, naikkan SATU tingkat, jalankan
`flutter pub outdated`, dan catat perubahannya di laporan fase berjalan.

---

## 3. Struktur repo

```
sewaan-app/
├── lib/                        # Aplikasi Flutter (scaffold Phase 3)
│   ├── main.dart               # Bootstrap (Supabase init + router)
│   ├── app/                    # router, theme (token brand), constants
│   ├── core/                   # supabase client, errors, result, validators
│   ├── features/               # auth, customer, partner, booking, payment,
│   │                           # admin, review, notification, maps (OSM)
│   ├── data/models|repositories
│   └── widgets/                # logo resmi, tombol besar, loading, error
├── assets/logo/logo-sewaan-final.jpg   # LOGO FINAL (5 Des 2026) — jangan diubah
├── supabase/
│   ├── config.toml
│   ├── migrations/0001-0006    # Skema + RLS + state machine + storage
│   ├── seed.sql                # 11 kategori + contoh subkategori
│   ├── functions/              # 8 Edge Function (Deno/TypeScript)
│   └── tests/                  # Harness uji lokal (PG16)
├── docs/PHASE-03-laporan.md
├── pubspec.yaml                # Dependensi dikunci (tanpa firebase/google maps)
├── .env.example                # NAMA variabel saja — tanpa nilai
└── README.md                   # File ini
```

### Platform folders (android/ + web/)

Folder `android/` dan `web/` **sengaja belum ada** di repo: keduanya
dibuat oleh `flutter create` di mesin pengembang (agar cocok dengan
Flutter 3.50.2 yang terinstal), bukan ditulis tangan:

```bash
cd sewaan-app
flutter create . --platforms android,web --org com.sewaan.app --project-name sewaan
flutter pub get
```

Setelah itu tambahkan manual:

- `android/app/src/main/AndroidManifest.xml`: izin
  `INTERNET`, `ACCESS_FINE_LOCATION`, `ACCESS_COARSE_LOCATION`,
  `POST_NOTIFICATIONS`.
- `web/index.html`: `<title>SEWAAN — Satu aplikasi, semua kebutuhan.</title>`.
- Ikon launcher: dibuat dari `assets/logo/logo-sewaan-final.jpg`
  (lihat §8).

---

## 4. Menjalankan backend lokal

### 4.1 Opsi A — Supabase lokal (butuh Docker)

```bash
supabase start
supabase db push        # jalankan migrasi 0001-0006
psql "postgresql://postgres:postgres@localhost:54322/postgres" \
  -f supabase/seed.sql
supabase functions serve --env-file .env   # Edge Function lokal
```

### 4.2 Opsi B — Supabase Cloud Free (yang dipakai proyek)

1. Riki membuat akun + project Supabase Free (K-1).
2. Hubungkan CLI: `supabase link --project-ref <ref>`.
3. `supabase db push` lalu jalankan `supabase/seed.sql` di SQL Editor.
4. Atur Secrets (Dashboard > Edge Functions > Secrets):
   `SUPABASE_URL`, `SUPABASE_ANON_KEY`, `SUPABASE_SERVICE_ROLE_KEY`,
   `XENDIT_API_KEY` (sandbox `xnd_development_...`),
   `XENDIT_WEBHOOK_TOKEN`, `NOTIFICATION_INTERNAL_KEY` (acak).
5. Deploy functions: `supabase functions deploy <nama>` (8 function).

### 4.3 Uji migrasi lokal (tanpa Supabase — PostgreSQL 16)

```bash
bash supabase/tests/run_local_tests.sh
```

Skrip ini membuat ulang database `sewaan_test`, menjalankan migrasi
0001–0006 + seed + uji fungsional + uji RLS, lalu melaporkan LOLOS/GAGAL
per butir. Hasil terakhir: **semua LOLOS** (lihat laporan Phase 3).

> Catatan: pengujian lokal memakai PostgreSQL 16, sedangkan Supabase
> memakai 17. Tidak ada sintaks khusus PG17 di migrasi — tetapi
> `supabase db push` ke project tetap wajib dijalankan + diuji ulang
> sebelum Phase 4 dinyatakan selesai.

---

## 5. Menjalankan aplikasi Flutter

```bash
cd sewaan-app
flutter pub get
flutter run \
  --dart-define SUPABASE_URL=https://<ref>.supabase.co \
  --dart-define SUPABASE_ANON_KEY=<anon-key>
```

**JANGAN** menulis URL/key di kode atau commit file `.env`.
Service role key **TIDAK PERNAH** dipakai aplikasi.

---

## 6. Edge Functions (8)

| Function | Tugas | Akses |
|---|---|---|
| `create-payment` | Buat invoice Xendit Sandbox (QRIS/VA/e-wallet) + idempotency | Pengguna login |
| `xendit-webhook` | Terima webhook, verifikasi token, update payment (idempotent) | Xendit (token) |
| `request-refund` | Refund via Xendit Sandbox | Admin |
| `transition-booking` | Wrapper RPC `transition_booking()` (state machine) | Pengguna login |
| `send-notification` | Notifikasi in-app (FCM **BELUM AKTIF**) | Admin / internal key |
| `admin-set-role` | Ubah role + cerminkan ke auth metadata | Admin |
| `request-payout` | Disbursement Xendit Sandbox ke rekening mitra | Admin |
| `confirm-manual-payment` | Konfirmasi transfer bank manual | Admin |

Semua function membaca secret dari environment (`Deno.env`) — tanpa
secret hardcode, tanpa kredensial palsu. `deno check` lolos untuk
kedelapan function (5 Des 2026).

---

## 7. Pembayaran — yang nyata vs simulasi

| Metode | Status | Keterangan |
|---|---|---|
| Tunai | **NYATA, berfungsi penuh** | Mitra konfirmasi di aplikasi |
| Transfer Bank Manual | **NYATA** | Instruksi dari `platform_settings.manual_bank_accounts`; pelanggan tandai sudah transfer (+ bukti ke bucket `payment_proofs`); admin konfirmasi via `confirm-manual-payment` |
| QRIS / VA / E-Wallet (Xendit) | **SIMULASI SANDBOX** | Bukan transaksi sungguhan; label "SIMULASI" wajib di UI/kode/laporan; key produksi DITOLAK function |

**Rekening transfer manual:** nilai di migrasi 0006 adalah **CONTOH**
(`0000000000` / `1111111111`). Riki mengisi nomor asli (K-14) lewat
Supabase Dashboard (`platform_settings` → `manual_bank_accounts`) —
**jangan** commit nomor rekening asli ke repo.

---

## 8. Ikon aplikasi

Ikon launcher Android/iOS dibuat DARI logo final
(`assets/logo/logo-sewaan-final.jpg` — huruf S gradasi Emerald→Mint
+ kepala cewek di ujung atas + kepala cowok di ujung bawah):

```bash
# Setelah flutter create (lihat §3), buat ikon dari file logo:
dart run flutter_launcher_icons  # bila paket ditambahkan di Phase 2/13
# ATAU: ekspor manual dari file sumber (JPG) ke berbagai ukuran dan
# letakkan di android/app/src/main/res/mipmap-*/ + ios/Runner/Assets.xcassets/
```

Aturan: jangan ubah bentuk S atau posisi kepala; jangan pakai ikon lain.
Bila Riki mengirim file PNG/SVG resmi, tambahkan di `assets/logo/` dan
perbarui `pubspec.yaml` + `lib/widgets/sewaan_logo.dart`.

---

## 9. Backup manual (pengganti PITR — Zero Budget)

Supabase Free **TIDAK** punya backup otomatis / PITR. Prosedur Rp0:

```bash
# Backup (berkala — minimal seminggu sekali + sebelum migrasi baru):
pg_dump "postgresql://postgres:<password>@db.<ref>.supabase.co:5432/postgres" \
  -F c -f backup/sewaan-$(date +%Y%m%d).dump

# Restore (uji di database kosong dulu):
pg_restore -d sewaan_restore backup/sewaan-20261205.dump
```

- File backup disimpan di luar repo (bukan di GitHub).
- Uji restore dilakukan sekali sebelum Phase 15; hasilnya dicatat.
- Pengingat: project Free **pause setelah 1 minggu tidak aktif** —
  aktifkan ulang manual di Dashboard sebelum demo/pengujian.

---

## 10. Deploy web — Cloudflare Pages Free

```bash
flutter build web --release \
  --dart-define SUPABASE_URL=https://<ref>.supabase.co \
  --dart-define SUPABASE_ANON_KEY=<anon-key>
# Hasil di build/web/ -> deploy:
#   Cloudflare Dashboard > Pages > Create > Direct Upload > pilih build/web
#   ATAU hubungkan repo GitHub (otomatis build tiap push).
# URL: https://sewaan.pages.dev (subdomain gratis; domain sendiri BELUM ADA).
```

## 11. Build APK Android (sideload — tanpa Play Store)

```bash
flutter build apk --release --split-per-abi \
  --dart-define SUPABASE_URL=https://<ref>.supabase.co \
  --dart-define SUPABASE_ANON_KEY=<anon-key>
# APK di build/app/outputs/flutter-apk/app-arm64-v8a-release.apk
# Instal manual di HP (sideload). Play Store BELUM TERBIT ($25 + persetujuan).
```

Keystore rilis dibuat lokal sekali (`keytool -genkey ...`), disimpan
di luar repo, dan dirujuk `android/key.properties` (file ini di-ignore).

---

## 12. Git & GitHub Free

```bash
git init
git add -A
git commit -m "SEWAAN Phase 3: backend + database scaffold"
# JANGAN push sebelum Riki memberi akun + nama repo (K-13):
git remote add origin https://github.com/<akun-riki>/<nama-repo>.git
git push -u origin main
```

`.gitignore` sudah melarang: `.env`, keystore, `google-services.json`,
hasil build, dan file kunci. Periksa dengan `git status` sebelum commit.

---

## 13. Kuota gratis yang dipakai (Zero Budget — cek ulang berkala)

| Layanan | Kuota Free (per 5 Des 2026) | Yang dijaga |
|---|---|---|
| Supabase Free | 2 project; DB 500 MB; storage 1 GB; egress 5 GB; 50.000 MAU; 500.000 Edge Function/bulan; log 1 hari | 1 project dipakai; pause setelah 1 minggu tidak aktif; tanpa PITR → backup manual (§9) |
| GitHub Free | Repo tanpa batas; Actions 2.000 menit/bulan | Repo dibuat Riki (K-13) |
| Cloudflare Pages Free | 500 build/bulan; file maks 25 MiB; bandwidth statis tanpa batas | Hosting statis saja; logika di Supabase |
| OpenStreetMap tiles | Gratis dengan atribusi + User-Agent + cache 7 hari | Jangan heavy use; peluncuran besar butuh izin/penyedia lain |
| Xendit Sandbox | Gratis (pengujian) | Simulasi saja |

---

## 14. Yang BELUM AKTIF (arsitektur siap, tidak dinyalakan)

- Google Maps (butuh billing) — peta memakai OSM + `flutter_map`.
- FCM push (butuh project Firebase) — notifikasi lokal + in-app.
- Xendit produksi + pencairan otomatis (butuh akun + dokumen legal).
- Domain sendiri, Play Store, backup otomatis/PITR, SMS/OTP.
  Lihat `docs/PHASE-03-laporan.md` bagian "Tidak bisa dipenuhi dengan Rp0".

---

## 15. Jangan lakukan ini

- Jangan commit `.env`, keystore, atau kredensial apa pun.
- Jangan menaruh service role key di aplikasi Flutter.
- Jangan mengubah skema tanpa migrasi baru.
- Jangan menyebut simulasi sebagai transaksi sungguhan.
- Jangan membuat akun Supabase/Firebase/Xendit/GitHub atas nama sendiri
  untuk proyek ini — akun dibuat Riki (K-1, K-13).
- Jangan menghapus kode yang sudah berfungsi tanpa pengganti.
