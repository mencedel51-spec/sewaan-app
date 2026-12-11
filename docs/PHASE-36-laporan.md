# LAPORAN PHASE 36 — Peringatan orderan + alamat wajib
## (Dua temuan uji live yang menghalangi peluncuran, 11 Des 2026)

**Tanggal:** 11 Desember 2026
**Status:** SELESAI (kode + build + rilis terverifikasi). Uji live ulang MASIH
MENUNGGU Riki — peluncuran TETAP DITAHAN sampai uji ulang lolos.
**Commit:** `00d2651` (alamat) + `a9801d1` (peringatan) + `d5c82c2`
(tombol tes + log polling) + `fd68328` (tes dua varian) + `94a9277`
(perbaikan MainActivity.kt).
**Build:** #48711106208 — `success`, headSha `94a9277`.

---

## 1. Temuan uji live Riki (pagi 11 Des 2026)

### Temuan 1 — Orderan masuk TANPA bunyi, getar, atau kartu

- Pesanan `SWN-20261211-0013` (Urut/Pijit, Rp75.000, tunai) dibuat
  10:39:48 WIB, status pending. Aplikasi MITRA TERBUKA (foreground),
  HP mode senyap. Tidak ada bunyi, tidak ada getar, tidak ada
  notifikasi sama sekali di bilah notifikasi — padahal kartu di Beranda
  berkata "Notifikasi keras: aktif".
- Uji kontrol berikutnya gagal semua: 0014 (tunai), 0015 (tunai), 0016
  (QRIS Rp75.000, 10:59:21 WIB, kemungkinan mode normal — ikon senyap
  tidak terlihat). **4 dari 4, nol notifikasi, di semua mode dan semua
  metode bayar.** Notifikasi tidak pernah jalan sama sekali.
- Jawaban Riki (10:48 WIB): MITRA terbuka saat pesanan dibuat; HP
  mode senyap; notifikasi TIDAK MUNCUL SAMA SEKALI (bukan hanya tanpa
  bunyi); getar di aplikasi lain + alarm HP masih menunggu jawaban.
- Pemeriksaan HP Riki SELESAI dan 100% bersih (tangkapan layar
  10:53 + 10:58 WIB): izin notifikasi AKTIF, spanduk AKTIF, putar suara
  AKTIF, getar AKTIF, izinkan notifikasi layar penuh AKTIF (awalnya
  mati, lalu dinyalakan Riki), layar kunci AKTIF (awalnya mati, lalu
  dinyalakan), channel **"Orderan baru" AKTIF**, "Pembaruan Pesanan"
  AKTIF, "2 kategori dihapus" (channel lama v1/v2 terhapus di init),
  izin DND diberikan. **Tidak ada lagi yang bisa disalahkan di sisi
  HP — kegagalan definitif di dalam aplikasi.**

Penyebab yang tersisa (belum terbukti, akan dipastikan tombol tes):
(a) polling tidak memanggil showNewOrder, atau (b) show() gagal
diam-diam — salah satu kandidatnya: `fullScreenIntent: true` ditolak
di Infinix Android 14 ini karena izin layar penuh sempat mati
(komentar lama mengklaim tanpa izin itu notifikasi tetap muncul
sebagai heads-up — klaim ini BELUM terbukti di perangkat ini).

### Temuan 2 — Pesanan bisa dibuat TANPA alamat sama sekali

- `SWN-20261211-0012` (10:32:23 WIB, lalu rejected): snapshot `"p"`,
  landmark `"p"`, tanpa address_id, tanpa pin.
- `SWN-20261211-0013` (10:39:48 WIB, pending): snapshot KOSONG,
  tanpa landmark, tanpa address_id, tanpa pin.
- `SWN-20261211-0014` (pending): snapshot KOSONG, tanpa address_id,
  tanpa pin.
- `SWN-20261211-0016` (QRIS, 10:59:21 WIB, pending): snapshot KOSONG
  — bug alamat terulang di jalur QRIS juga.
- Riki SENGAJA mengosongkan kolom alamat lalu pesan — dan pesanan
  lolos. Bypass TERBUKTI di alur nyata.
- **Reproduksi dengan build saat ini (widget test, bukan teori):**
  halaman Checkout ASLI dipompa dengan repository palsu — alamat
  kosong, `"p"`, dan 9 karakter SEMUA DITAHAN (createBooking tidak
  dipanggil); alamat valid lolos dan createBooking dipanggil 1x.
  Artinya form build saat ini TIDAK bocor. Pesanan 0012–0016 hampir
  pasti dibuat dari APK konsumen LAMA (sebelum validator 10 Des
  09:00 WIB). Pengaman di bawah form tetap WAJIB, karena APK lama
  masih bisa memesan — dan itulah yang dibangun di ronde ini.

---

## 2. Perbaikan — alamat (temuan 2)

Aturan yang dikunci Riki: alamat tertulis minimal 10 karakter; pin
peta tetap opsional (alamat lengkap + landmark/foto sudah cukup untuk
mitra; pin wajib bisa memblokir pesanan sah). Di bawah form, syaratnya
minimal SATU sinyal lokasi: snapshot ≥ 10 karakter, ATAU address_id,
ATAU pin lat+lng. Alternatif yang ditolak: "alamat + pin/alamat
tersimpan wajib" (terlalu ketat).

- **Baru `lib/core/booking_address.dart`:** `minAddressLength = 10`,
  `hasLocationSignal(...)`, `validateCheckoutAddress(...)`,
  `missingAddressMessage`.
- **Checkout:** validator form memakai `validateCheckoutAddress`
  (sama dengan sebelumnya, kini satu sumber kebenaran); repository
  bisa di-inject dari konstruktor hanya untuk widget test.
- **`BookingRepository.createBooking`:** guard di baris pertama,
  sebelum menyentuh Supabase — alamat tanpa sinyal lokasi ditolak
  dengan pesan yang bisa dibaca. Ini menahan APK lama maupun klien
  lain apa pun.
- **Migrasi `0032_bookings_address_required.sql` (BELUM di cloud):**
  CHECK `bookings_location_required` (snapshot ≥ 10 ATAU address_id
  ATAU lat+lng), `NOT VALID` karena 0012–0014–0016 sudah melanggar.
  `VALIDATE CONSTRAINT` baru boleh dijalankan SETELAH pesanan
  pelanggar yang masih pending diselesaikan/dibatalkan.
- **Detail pesanan mitra** sudah menampilkan address_snapshot (baris
  290) + landmark + foto rumah + pin bila ada — bukan cacat.
- **Komentar usang diperbaiki:** `booking_detail_page.dart` sempat
  mengklaim bookings tidak punya lat/lng dan tidak menyimpan
  address_id — salah sejak migrasi 0021. Navigasi kini memakai pin
  bila ada (akurat), lalu alamat tertulis.

**Bukti migrasi 0032 (Postgres lokal via pgserver — VM ini tidak
punya PostgreSQL sistem dan apt macet di mirror):** tabel minimal +
3 baris pelanggar → migrasi diterapkan SUKSES → insert kosong DITOLAK
→ insert `"p"` DITOLAK → 3 insert valid (snapshot ≥ 10, address_id,
pin) SUKSES → VALIDATE DITOLAK selama pelanggar lama ada. Semua OK.
Kolom di cloud sudah diperiksa: address_snapshot text NOT NULL,
address_id uuid, latitude/longitude double precision. Skrip:
`/tmp/pgtest36/test0032.py`.

---

## 3. Perbaikan — peringatan orderan (temuan 1)

Kartu lama BERBOHONG: "Notifikasi keras: aktif" hanya memeriksa izin
DND, padahal bila izin notifikasi sistem ditolak, `show()` diam-diam
tidak menampilkan apa-apa. Ronde ini memperbaikinya:

- **Getar dulu, baru tampil:** `showNewOrder()` kini memanggil
  StrongVibration SEBELUM `show()`, dan `show()` dibungkus
  try/catch. Bila `show()` melempar, getar sudah jalan.
- **Buka layar otomatis:** polling Beranda Mitra kini membuka layar
  "pesanan masuk" otomatis sekali per pesanan (in-app, tidak
  tergantung notifikasi sistem). Sebelumnya tidak ada yang membuka
  layar itu — masuknya hanya lewat ketukan notifikasi.
- **Init tidak lagi bisa mematikan aplikasi diam-diam:**
  `init()` menangkap error, mencatatnya, memeriksa
  `areNotificationsEnabled()` setelah meminta izin, dan tidak
  melempar. `main_partner.dart` membungkus init dengan try/catch.
- **Kartu status JUJUR (dua status terpisah):** izin notifikasi
  sistem DITOLAK → kartu merah + tombol "Buka Pengaturan" (membuka
  halaman Notifikasi aplikasi via channel native baru
  `sewaan/notification_settings`); izin OK + DND diberikan → hijau
  "aktif"; izin OK + DND belum → panduan DND seperti sebelumnya;
  belum bisa diperiksa → netral, bukan klaim aktif.
- **Kartu diagnostik (baru, bisa dibaca dari HP):** polling terakhir
  (jam, jumlah pending/baru), peringatan terakhir (jam, getar
  OK/GAGAL, tampil OK/GAGAL, error), error init, dan **error
  polling** — kegagalan polling yang dulu diam-diam return kini
  tercatat dan terlihat.
- **Kegagalan polling terlihat:** bila `myBookings` bukan Ok, polling
  mencatat error ke diagnostik (bukan return senyap). Bila memuat
  daftar "sudah dinotifikasi" gagal, polling tetap mulai dengan
  daftar kosong (semua pending lama dibunyikan sekali — lebih baik
  daripada tidak ada peringatan) + error dicatat.
- **Tombol "Tes Notifikasi" (baru):** dua varian, tanpa membuat
  pesanan — (A) dengan layar penuh seperti orderan asli, (B) tanpa
  layar penuh. Keduanya memakai channel yang SAMA dengan orderan
  asli (jadi bila channel mati, tes pun gagal — itu yang ingin
  dibuktikan), tanpa ongoing dan tanpa tombol Terima/Tolak, tanpa
  menyentuh hitung mundur layar pesanan masuk. Hasilnya langsung
  tampil di SnackBar + kartu diagnostik. Bila B tampil tapi A tidak,
  fullScreenIntent adalah penyebabnya; bila keduanya tidak tampil,
  penyebabnya channel/polling.
- **Keterbatasan jujur (tetap berlaku):** tanpa FCM, aplikasi yang
  dimatikan total TIDAK bisa dibangunkan. Yang diperbaiki adalah
  semua jalur saat aplikasi berjalan (foreground/background).

---

## 4. Bukti test & analisis

- **Flutter test: 319/319 lolos** — termasuk 19 test baru Phase 36:
  aturan sinyal lokasi, validator, guard createBooking (kosong/"p"
  ditolak sebelum Supabase; alamat valid lolos guard), isi migrasi
  0032, diagnostik (awal, copyWith, ringkasan, hapus error polling),
  showNewOrder/showTestAlert tanpa init (mencatat "belum siap",
  tidak mengubah hitung mundur), recordPoll gagal→sukses, dan
  **4 widget test halaman Checkout asli** (kosong/"p"/9 karakter
  ditahan, valid lolos).
- **`flutter analyze --no-fatal-infos`: 0 error, 0 warning**
  (172 info — sama seperti sebelum ronde ini).
- **Insiden build:** build pertama ronde ini (#48710454667) GAGAL di
  `compileConsumerReleaseKotlin` — satu baris MainActivity.kt
  (`private fun vibrator(): Vibrator? =`) terhapus saat edit.
  `flutter analyze` TIDAK memeriksa Kotlin; kesalahan baru ketahuan
  di CI. Sudah diperbaiki (commit `94a9277`) dan dicatat di
  AGENTS.md: setelah mengedit .kt, selalu baca `git diff` file itu.
  Build pengganti (#48711007226) dibatalkan karena membawa bug yang
  sama; build final #48711106208 sukses.
- Secret scan diff: bersih.

---

## 5. Build & APK terverifikasi

Build **#48711106208** — conclusion `success`, headSha `94a9277`.

| | Konsumen | Mitra |
|---|---|---|
| Ukuran | 63.311.090 byte | 63.286.606 byte |
| SHA-256 | `93f1863e482920001d969c99125587342dfe947759413303b970660f5e6a49f8` | `ba4a3f4766cae64af5a0d94cc98032b8453095393b99ed3a53aa5fbab582d601` |
| Package | `com.example.sewaan` | `com.example.sewaan.mitra` |
| Label | SEWAAN | SEWAAN MITRA |
| libapp.so arm64 | `c191330f14f163f41a39e3103be5d50166a552a284b57efbea6edb638e593d41` | `7086aa414f57e2654f4070f05be57e1073c2d7a0471c146cb8622963a4a76caf` |
| Izin | lokasi, DND, internet, POST_NOTIFICATIONS, USE_FULL_SCREEN_INTENT, VIBRATE | sama |
| Sidik jari penandatangan | `5A:D9:35:68:6D:68:6D:1D:C1:DF:BB:43:3E:D9:19:11:F6:84:83:FD:63:AA:68:CD:B4:3D:C6:FD:6D:02:6B:11` (permanen, sama dengan ronde sebelumnya) | sama |

Kedua libapp.so BERBEDA — ikon/APK tidak tertukar. Tautan stabil
sudah diunduh tanpa login dan cocok persis ukuran + SHA:

- https://github.com/mencedel51-spec/sewaan-app/releases/download/v0.1-sewaan/sewaan-konsumen.apk
- https://github.com/mencedel51-spec/sewaan-app/releases/download/v0.1-sewaan/sewaan-mitra.apk

---

## 6. Yang masih butuh Riki (urut)

1. **Pasang kedua APK baru** (tautan di atas). APK konsumen lama
   adalah sumber pesanan tanpa alamat — jangan uji dengan APK lama.
2. **Jalankan migrasi 0032 di Termux** (0031 SUDAH di cloud —
   diverifikasi 11 Des ~11:20 WIB: `schema_migrations` memuat 0031
   dan tabel `partner_emergency_alerts` terbentuk; tombol darurat
   sudah bisa dipakai):
   ```bash
   bash supabase/run-push-0032.sh
   ```
   Pengaman alamat di database baru aktif setelah ini. Jangan
   jalankan VALIDATE CONSTRAINT sebelum pesanan 0013–0016
   diselesaikan.
3. **Uji tombol tes (tanpa membuat pesanan):** buka MITRA → Beranda
   → kartu "Diagnostik notifikasi orderan" → ketuk **"Tes
   Notifikasi"** lalu **"Tes (tanpa layar penuh)"**. Laporkan untuk
   tiap varian: apakah muncul + bunyi + getar, dan apa kata SnackBar
   + kartu diagnostiknya (kirim tangkapan layar kartunya).
   - B tampil, A tidak → fullScreenIntent penyebabnya.
   - Keduanya tidak tampil → channel/polling (lihat baris polling
     di kartu diagnostik).
   - Keduanya tampil → show() sehat; penyebabnya polling.
4. **Uji pesanan sungguhan:** buat pesanan dengan alamat lengkap
   saat MITRA foreground — periksa bunyi, getar, layar pesanan
   masuk otomatis, hitung mundur, terima/tolak. Ulangi di kondisi
   senyap / background / HP terkunci (aplikasi dimatikan total
   tetap tidak bisa dibangunkan — itu batasan yang diketahui).
5. **Uji alamat:** coba alamat kosong dan satu huruf di aplikasi
   konsumen — keduanya HARUS ditolak dengan pesan "Tulis alamat
   lengkap (minimal 10 karakter)."
6. **Pesanan 0013–0016 (semua masih pending, 0012 sudah rejected):**
   tolong diputuskan — dibatalkan/ditolak dari aplikasi — sebelum
   VALIDATE CONSTRAINT dijalankan. Jangan dihapus diam-diam tanpa
   keputusan Riki.

**Peluncuran TETAP DITAHAN** sampai uji ulang di atas lolos.

---

## 7. Tambahan 11 Des 2026 — Phase 36b + 36c: AKAR MASALAH notifikasi

### Bukti penentu (kartu diagnostik Riki, 12:33 WIB)

- "Polling terakhir 12:33:32 — 10 pending, 6 baru."
- "Peringatan terakhir: 12:26:17 • getar OK • tampil OK" (dari tombol
  tes — bukan otomatis).

Polling JALAN dan MELIHAT pesanan baru, tapi `showNewOrder` tidak
pernah dipanggil untuk pesanan sungguhan. Uji pesanan 0017
("Jl Kodok Rt 04", alamat valid, dibuat 12:28:33 WIB) juga gagal
total: tidak ada bunyi/getar, bilah notifikasi hanya berisi kedua
notifikasi tes.

### Akar masalah: ID notifikasi meluap int 32-bit

`notificationIdForBooking` mengambil 8 digit hex pertama UUID
pesanan sebagai angka. Tiga pesanan nyata MELUAP (batas int32
2.147.483.647):

- 0013: 0x82A0532E = 2.191.545.134 — MELUAP
- 0015: 0xE17C4A44 = 3.783.019.076 — MELUAP
- 0016: 0xA6A56F01 = 2.795.859.713 — MELUAP
- 0014: 1.790.087.323 — muat; 0017: 1.003.434.886 — muat.

Platform channel mengirim int sebesar itu sebagai Long, dan kode
native `flutter_local_notifications` 17.2.4 melempar
`ClassCastException` di `(Integer) arguments.get(...)` — BAIK di
`cancel()` MAUPUN di `show()` (`(int) arguments.get("id")`).
Diverifikasi langsung dari sumber plugin di pub-cache
(`FlutterLocalNotificationsPlugin.java` baris 1585–1589 dan 1995).

Rantai lengkapnya: daftar "sudah diberitahu" berisi pesanan lama
(mis. 0011 selesai, 0012 ditolak). Setiap polling menjalankan loop
pembatalan notifikasi basi — TANPA try/catch. Di ID pertama yang
meluap, `cancel()` melempar dan seluruh `_pollNewOrders` gugur
SEBELUM loop peringatan (dan sebelum loop pengingat ulang). Polling
sempat mencatat "N baru", lalu mati diam-diam — setiap polling,
selamanya. Tombol tes lolos karena memakai ID 0 dan 2.

Hipotesis lain yang DIPERIKSA dan GUGUR:
- Baseline/seed yang menelan pesanan: TIDAK ADA — daftar
  sudah-diberitahu hanya ditulis di satu tempat, SETELAH loop
  peringatan; polling pertama setelah buka memang dirancang
  membunyikan pesanan yang masuk saat aplikasi tutup.
- `lastAlertCycle` hanya didengar incoming_order_page: benar, tapi
  bukan penyebab — polling memanggil showNewOrder langsung dan
  Beranda membuka layar pesanan masuk langsung.
- 0017 "bukan baru": salah — fresh = pending dikurangi daftar
  sudah-diberitahu; ID 0017 tidak pernah ada di daftar itu.
- Timer berhenti saat foreground: salah — jalan selama Beranda
  terpasang.
- `deliverUnreadInbox` melempar: salah — semua jalurnya try/catch
  (`inboxMessageFor` null-safe).

Fakta satu HP (Riki 12:31 WIB): Riki memakai SATU HP untuk 2
aplikasi — MITRA otomatis keluar saat dia pindah ke SEWAAN. Jadi
saat pesanan dibuat, MITRA memang tidak berjalan; peringatan HANYA
bisa bunyi saat MITRA dibuka kembali. Ini menjelaskan SKENARIO-nya,
bukan mekanismenya.

### Perbaikan

- **36b** (commit `32d4155`): tiap langkah polling punya try/catch
  sendiri (inbox, batal basi per-ID, pengingat ulang per-pesanan,
  peringatan fresh per-pesanan, simpan daftar, buka layar) —
  kegagalan satu langkah tidak boleh mematikan yang lain, dan
  kegagalan DICATAT di diagnostik. Kartu diagnostik kini menampilkan
  **"peringatan dikirim N"** di samping "N baru".
- **36c** (commit `2e8ece8`): `notificationIdForBooking` di-mask ke
  31 bit (`& 0x7FFFFFFF`, 0 → 1) — selalu muat di int32,
  deterministik per pesanan, ID yang tadinya sudah muat TIDAK
  BERUBAH. `cancelNewOrder` dibungkus try/catch. Test regresi memakai
  ID nyata 0013–0017 (muat, stabil, berbeda).
- Build 36b dibatalkan supaya Riki cukup pasang SATU APK berisi
  keduanya. Build gabungan **#48722473104** (headSha `2e8ece8`):
  `success`. Test **321/321**, analyze 0 error 0 warning.

### APK 36b+36c terverifikasi

| | Konsumen | Mitra |
|---|---|---|
| Ukuran | 63.311.090 byte (sama persis dengan Phase 36 — kebetulan; isi BERBEDA, SHA membuktikan) | 63.302.990 byte |
| SHA-256 | `bea502835d99efd7fafadd69363fc5107f78c59300c9446bb6bb243445c88033` | `cadd72e71c9dae8db3bf3c70666519cfa67bd142d2aa4e49d17501d32b39556e` |
| Package | `com.example.sewaan` | `com.example.sewaan.mitra` |
| Label | SEWAAN | SEWAAN MITRA |
| libapp.so arm64 | `3db247d89298f704274b7acdcaf1717e9b18c5faf4a9890fff6febae8503352e` | `02cbef0f9cefec5a71fbc4d584a8f4b40930e30eff35575b6d3d711404da6c4b` |
| Izin + sidik jari | sama seperti Phase 36 (permanen `5A:D9:35:68…`) | sama |

Release `v0.1-sewaan` diganti; kedua tautan stabil diunduh tanpa
login dan cocok persis ukuran + SHA. Catatan: unduhan pertama
tautan konsumen sempat mengembalikan SHA LAMA (cache CDN GitHub —
ukuran lama dan baru SAMA persis) — unduhan ulang beberapa menit
kemudian sudah mengembalikan SHA baru. Bila Riki mengunduh dan
mendapat APK lama, tunggu sebentar lalu unduh ulang.

### Efek samping 0032: pesanan uji MEMBEKU (dan penyelesaiannya)

Riki mengetuk "Terima" pada 0015 (12:27 WIB) dan mendapat
`PostgrestException ... violates check constraint
"bookings_location_required", code: 23514`. CHECK NOT VALID tetap
ditegakkan di SETIAP UPDATE — 0013–0016 tidak bisa Terima/Tolak/
Batal dari aplikasi. Pesan error mentah itu tampil ke pengguna —
lokasi: `partner_repository.dart:308` (`transitionBooking`
mengembalikan `'Status gagal diubah: $e'`) — perlu pesan ramah di
ronde berikut.

Riki MENYETUJUI penghapusan 0013–0016 (~12:44 WIB), lalu menambah
0017 ("hapus saja sekalian"). Skrip disiapkan + teruji di Postgres
lokal (commit `4cdf515`): `supabase/run-cleanup-0013-0017.sh` +
`supabase/cleanup-0013-0017.sql` — hapus 5 payments dulu (FK
RESTRICT) lalu 5 bookings, pengaman menggagalkan transaksi bila
target bukan tepat kelima kode itu / datanya sudah berubah; uji
lokal: DELETE 5 + DELETE 5, 0 baris tersisa, run kedua ditolak
pengaman. **BELUM DIJALANKAN di cloud** — Riki yang menjalankan
dari Termux:

```bash
bash supabase/run-cleanup-0013-0017.sh
```

Migrasi 0032 TERKONFIRMASI SUDAH DI CLOUD (list_migrations
12:44 WIB) — Riki sudah menjalankannya sendiri sebelum 12:27.
Setelah cleanup berhasil, yang tersisa hanyalah VALIDATE
CONSTRAINT (langkah terpisah).

### Uji ulang yang ditunggu (APK 36b+36c)

1. Pasang kedua APK baru dari tautan di atas.
2. Jalankan cleanup di atas (bila belum), lalu buat pesanan
   sungguhan dengan alamat lengkap saat MITRA foreground — periksa
   bunyi, getar, layar pesanan masuk otomatis.
3. **Yang paling menentukan:** buat pesanan di SEWAAN saat MITRA
   tidak berjalan (skenario satu HP yang sebenarnya), lalu buka
   MITRA — peringatan HARUS bunyi saat Beranda dibuka, dan kartu
   diagnostik harus menunjukkan "peringatan dikirim" sama dengan
   jumlah "baru". Bila masih 0, kirim tangkapan layar kartu
   diagnostiknya — kini ada baris error langkahnya.
4. Target peluncuran jam 15:00 sudah tidak keburu; peluncuran
   tetap ditahan sampai uji ulang ini lolos.


---

## 7. Penutup ronde (11 Des 2026 sore) — SEMUA UJI LIVE LOLOS

Tenggat 15:00 dan 17:00 tidak keburu; Riki beristirahat dulu
(belum tidur dari semalam), lalu melanjutkan sore harinya.
Hasil akhirnya, semua di HP Riki sendiri:

1. **Peringatan pesanan sungguhan LOLOS** (16:35 WIB): begitu
   MITRA dibuka dengan APK 36b+36c, pesanan 0018 (dibuat 12:30,
   tertahan pending sejak siang karena bug lama) langsung bunyi +
   getar + layar ORDERAN BARU terbuka sendiri. Riki menerimanya;
   status completed (terverifikasi cloud). Janji Phase 18 ditepati.
2. **Alamat kosong ditolak LOLOS** (16:37 WIB): aplikasi konsumen
   baru menolak dengan pesan "Alamat pengerjaan wajib diisi
   (minimal 10 karakter), atau pilih alamat tersimpan, atau
   tandai pin lokasi di peta." Tidak ada pesanan tercipta.
3. **Mode senyap LOLOS** (16:41 WIB, Riki: "Udah.. sesuai yg aku
   mau"): pesanan baru di mode senyap berbunyi + bergetar.

Database dibersihkan tuntas:

- Cleanup 0013–0017: Riki menjalankan (12:57 WIB), DELETE 5+5,
  verifikasi 0/0 dua pihak.
- Cleanup 6 pelanggar lama (0002, 0003, 0007, 0009, 0010, 0012):
  disetujui Riki (termasuk 0010 yang payment-nya PAID — Riki
  menegaskan tidak memakai saldo sungguhan). Percobaan pertama
  GAGAL + rollback bersih (16:44 WIB): FK notifications.booking_id
  SET NULL memicu UPDATE yang ditolak guard_notifications_update();
  ada 9 baris notifications terkait (conversations +
  partner_emergency_alerts 0 baris). Perbaikan: hapus 9
  notifications dulu, lalu 6 payments, lalu 6 bookings — teruji
  lokal dengan trigger guard ditiru (commit `15803ab`). Riki
  menjalankan ulang (17:04 WIB): DELETE 9/6/6, verifikasi 0/0/0.
- VALIDATE CONSTRAINT bookings_location_required: pelanggar 0,
  convalidated = t (terverifikasi dua pihak). Aturan alamat kini
  terkunci penuh untuk semua baris.
- Pending tersisa hanya 0004 + 0005 (keduanya ada pin, tidak
  membeku) — Riki menolaknya di aplikasi supaya berhenti berbunyi.

**Seluruh penghalang teknis peluncuran beres.** Tersisa: keputusan
peluncuran Riki + rekrutmen mitra (~40, pendekatan langsung) +
susur kampung.

Catatan antrean perbaikan kecil (bukan penghalang): (1) header
kartu pesanan masuk — teks "SEWAAN / SEWAAN MITRA" tumpang tindih
dengan "ORDERAN BARU"; (2) nama pelanggan tampil generik
"Pelanggan" (Info Pelanggan jalan: "5 pesanan selesai") — periksa
resolusi nama untuk pesanan dari akun lain; (3) checkout
menampilkan "Biaya layanan: Dihitung server" + "Total dibayar:
Minimal Rp 75.000" — biaya layanan terkunci Rp0, tampilkan
"Biaya layanan: Rp0" + total pasti; (4) pesan error mentah
PostgrestException di transitionBooking perlu pesan ramah.
