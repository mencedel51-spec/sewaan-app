# Phase 37 — Tombol "Chat Pelanggan" untuk Mitra

**Perintah Riki:** 11 Des 2026 17:09 WIB — "Buatkan sekarang".
**Commit:** `9383778`. **Migrasi:** 0033 (perlu di-push Riki).

## Masalah

Pelanggan bisa memulai chat ("Chat Mitra" di detail pesanan),
mitra hanya bisa membalas dari menu Chat di Beranda. Mitra TIDAK
bisa memulai chat dari detail pesanan — padahal aturan
anti-pesanan-palsu yang terkunci mewajibkan mitra mengonfirmasi
via chat in-app sebelum berangkat. Tanpa tombol ini aturan itu
tidak bisa jalan bila pelanggan tidak chat duluan.

## Yang dibangun

- **Tombol "Chat Pelanggan"** di detail pesanan mitra
  (`partner_booking_detail_page.dart`), lebar penuh, di atas tombol
  Butuh Bantuan. Tampil hanya di pesanan AKTIF (pending / accepted /
  on_the_way / in_progress — himpunan yang sama dengan tombol
  Bantuan); selesai/ditolak/dibatalkan tidak menampilkan tombol
  (riwayat tetap bisa dibuka dari menu Chat). Warna dari tema —
  kontras aman mode terang + gelap. Saat membuka, tombol nonaktif
  dengan label "Membuka chat...".
- **ChatService.openCustomerConversationForBooking** (sisi mitra):
  membuka/membuat thread yang SAMA dengan yang dilihat pelanggan
  (kind 'partner', terikat booking yang sama — indeks unik 0009
  mencegah thread ganda). Hanya mitra pemilik pesanan yang boleh
  (partner_profiles.user_id harus sama dengan pengguna login).
  Kegagalan tampil sebagai pesan ramah, bukan error mentah.
  Nomor HP/WhatsApp pelanggan tetap TIDAK ditampilkan.
- **Migrasi 0033** (`0033_partner_start_chat.sql` +
  `run-push-0033.sh`): kebijakan insert conversations (0009) hanya
  mengizinkan customer_id = auth.uid(), jadi mitra yang membuat
  thread untuk pesanannya akan ditolak RLS. Kebijakan diperluas
  sempit: mitra boleh membuat percakapan kind 'partner' hanya bila
  partner_id = dirinya, booking_id terisi, pesanan itu miliknya,
  dan customer_id cocok dengan pelanggan pesanan itu (anti-spam —
  tidak bisa chat pelanggan sembarangan).
- Teks kosong daftar Chat mitra diperbarui: menyebut tombol Chat
  Pelanggan di detail pesanan sebagai cara memulai.

## Bukti

- **Postgres lokal dengan RLS sungguhan** (auth.uid() ditiru):
  sebelum 0033 insert mitra DITOLAK; sesudah 0033 mitra pemilik
  pesanan LOLOS; mitra lain ditolak; customer_id salah ditolak;
  tanpa booking ditolak; jalur pelanggan (support) tetap jalan.
- **Flutter test 326/326 lolos** (5 test baru: kapan tombol tampil,
  rute thread, isi migrasi 0033).
- **`flutter analyze --no-fatal-infos`: 0 error, 0 warning**
  (172 info, sama seperti sebelumnya).

## Yang perlu Riki

1. Push migrasi 0033 dari Termux (sebelum itu, membuat thread baru
   dari tombol ini gagal dengan pesan ramah; membuka thread yang
   sudah dibuat pelanggan tetap jalan):

   ```bash
   bash supabase/run-push-0033.sh
   ```

2. Pasang APK baru (tautan stabil yang sama), lalu uji live: buka
   detail pesanan aktif di MITRA → ketuk Chat Pelanggan → kirim
   pesan → periksa di aplikasi konsumen thread yang sama menerima
   pesanan itu.

---

## Tambahan: chat Kontrakan (Riki 11 Des 2026 17:10 WIB)

Riki bertanya apakah fitur ini untuk semua kategori termasuk Sewa
Kontrakan. Kategori jasa tercakup otomatis (alur booking yang
sama); Kontrakan belum — layarnya terpisah dan belum ada chat
penyewa <-> pemilik. Ditambahkan di ronde yang sama:

- **Tombol "Chat Pemilik"** di Pesanan Kontrakan Saya (penyewa) dan
  **"Chat Penyewa"** di Pesanan Kontrakan (pemilik), thread yang
  sama, terikat pesanan kontrakan — untuk koordinasi survei.
  Tampil pada status menunggu_konfirmasi / menunggu_survei / deal
  (mulai pembayaran diklaim sampai deal). Sebelum bayar belum ada
  chat (koordinasi tetap di dalam alur escrow); status akhir dan
  survei_tidak_cocok ditangani admin. Chat sebelum memesan (dari
  halaman detail listing) tidak termasuk ronde ini.
- **Migrasi 0034**: kolom conversations.kontrakan_order_id, indeks
  unik satu thread per pesanan kontrakan, indeks "tanpa booking"
  dibuat ulang (thread kontrakan tidak bertabrakan dengan chat
  kartu mitra), kebijakan insert diperluas untuk pemilik pesanan
  kontrakan (klausul booking 0033 dipertahankan persis).
  `run-push-0034.sh` menerapkan 0033 dulu lalu 0034 — satu perintah
  untuk Riki, aman diulang. Jangan menjalankan run-push-0033.sh
  sesudahnya.
- ChatService.openKontrakanOrderConversation: kedua sisi boleh,
  pengguna login harus penyewa atau pemilik pesanan itu. Jalur
  chat jasa lama tidak menyentuh kolom baru sebelum 0034 di-push,
  jadi tidak ikut rusak.
- Bukti: Postgres lokal RLS — pemilik lolos, pemilik lain ditolak,
  penyewa salah ditolak, klausul 0033 tetap jalan, chat kartu
  tidak bertabrakan, thread ganda ditolak indeks unik. Test
  330/330, analyze 0 error 0 warning.

---

## Tambahan: jadwal survei Kontrakan (Riki 11 Des 2026 17:11 WIB)

"Buatkan juga fitur jadwal survey mereka."

- **Migrasi 0035**: kolom `survey_proposed_at` /
  `survey_proposed_by` / `survey_agreed_at` di kontrakan_orders +
  RPC `kontrakan_survey_schedule` (SECURITY DEFINER, satu-satunya
  jalan mengubahnya — pola kontrakan_transition). Validasi:
  pemanggil penyewa/pemilik pesanan itu, alur survei, status
  menunggu_bayar/menunggu_konfirmasi/menunggu_survei, usulan besok
  s.d. +14 hari jam 08.00–17.00 WIB, setuju hanya pihak bukan
  pengusul, usulan baru mengosongkan kesepakatan lama.
  `run-push-0035.sh` menerapkan 0033 → 0034 → 0035 (satu perintah).
- **Penyewa** mengusulkan jadwal saat memilih "Survei dulu" di
  detail kontrakan (pemilih tanggal + chip jam 08–17), tersimpan
  sesudah order dibuat; negosiasi berlanjut di kartu pesanan kedua
  pihak (Setujui jadwal / Usulkan jadwal lain) sampai sepakat.
  Keadaan selalu jelas: belum ada usulan / menunggu pemilik /
  menunggu penyewa / disepakati + tampil di kedua kartu.
- **Pengingat**: notifikasi lokal terjadwal 2 jam sebelum survei
  (mode tidak-exact, tanpa izin alarm khusus), dijadwalkan di HP
  masing-masing saat kesepakatan dibuat/terlihat. Keterbatasan
  jujur tanpa FCM: aplikasi mati total / belum dibuka lagi sesudah
  kesepakatan tidak bisa dijamin berbunyi.
- Bukti: Postgres lokal RPC 13 kasus (usul/setuju/bolak-balik,
  setuju-sendiri ditolak, orang luar ditolak, waktu lampau/hari
  ini/>14 hari/jam 19 ditolak, alur direct ditolak, status deal
  ditolak). Test 338/338, analyze 0/0.

## Tambahan: konfirmasi pin checkout (Riki 11 Des 2026 17:17 WIB)

Kekhawatiran: pin asal ketuk / GPS meleset mengantar Navigasi
mitra ke titik salah.

- Pin yang baru ditandai (ketuk peta / lokasi saat ini) memunculkan
  **langkah konfirmasi**: peta diperbesar (zoom 17), instruksi
  "Geser pin tepat ke rumahmu", tombol **"Ya, ini rumah saya"**
  (+ Hapus pin). Pesanan tidak bisa dibuat selama pin belum
  dikonfirmasi; hanya pin terkonfirmasi yang tersimpan. Pin alamat
  tersimpan dianggap sudah terkonfirmasi; mengubahnya butuh
  konfirmasi lagi.
- **Akurasi GPS buruk (> 30 m)** diberi peringatan merah untuk
  menggeser/ketuk pin manual (akurasi dari Geolocator diteruskan
  pemilih lokasi).
- Alamat tertulis tetap wajib di UI checkout (validator ≥ 10
  karakter, sudah berlaku) meskipun ada pin; constraint database
  tetap pengaman belakang, tidak diubah.
- Detail pesanan mitra: alamat + patokan tetap utama; pin berlabel
  **"Pin ditandai pelanggan"** + petunjuk konfirmasi via Chat
  Pelanggan bila ragu. Navigasi tetap pin bila ada, alamat bila
  tidak.

Satu APK untuk semuanya (chat jasa + chat kontrakan + jadwal
survei + konfirmasi pin) — Riki cukup pasang sekali. Perintah
database untuk Riki:

```bash
bash supabase/run-push-0035.sh
```

---

## Tambahan: notifikasi admin saat mitra baru mendaftar (Riki 18:17 WIB)

"Buat sekalian" — lonceng aplikasi admin berbunyi saat ada mitra
baru, melengkapi pemantauan WhatsApp tiap jam.

- **Migrasi 0036**: trigger AFTER INSERT di partner_profiles khusus
  status 'pending' -> semua pengguna role admin menerima
  notifikasi "Mitra baru mendaftar: [nama] mendaftar sebagai mitra
  — menunggu verifikasi KTP." (tipe verification, tanpa booking).
  SECURITY DEFINER (notifications tidak punya kebijakan INSERT
  klien). Anti-duplikasi: hanya insert (update profil tidak
  memicu) + user_id unik (satu akun satu pendaftaran); profil
  langsung verified tidak memicu; admin yang mendaftar jadi mitra
  tidak menotifikasi dirinya.
- **Aplikasi**: ketuk notifikasi tipe verification membuka
  /admin/verifikasi-mitra langsung; tipe lain tetap informatif.
  Lonceng + polling Phase 28 menampilkan seperti notifikasi lain.
- Bukti: Postgres lokal 7/7 (admin dapat, isi benar, non-admin
  tidak, update tidak menggandakan, verified tidak memicu, admin
  lain dapat, diri sendiri tidak). Test 340/340, analyze 0/0.
- Cakupan sesuai permintaan: hanya pendaftaran mitra. Notifikasi
  pengaduan baru / klaim pembayaran = opsi lanjutan, belum dibuat.

Perintah database untuk Riki (menerapkan 0033-0036 berurutan,
yang sudah ada dilewati):

```bash
bash supabase/run-push-0036.sh
```

---

## Tambahan: alur kontrakan baru — survei gratis, bayar belakangan (Riki 18:34 WIB)

Dari lapangan/Facebook: penyewa tidak mau transfer duluan, takut
listing palsu / DP hilang. Aturan lama "bayar dulu, tanpa tunai"
dilonggarkan khusus kontrakan atas keputusan Riki.

- **Survei gratis**: pesanan jalur survei langsung
  `menunggu_survei` (trigger server memaksa status awal + cap
  pembayaran kosong — klien tidak bisa membuat pesanan "sudah
  bayar"). Jadwal survei 0035 + chat pemilik sejak awal. Tidak
  cocok = `batal`, tidak ada uang bergerak.
- **Cocok → `menunggu_pembayaran`**, penyewa memilih **Tunai ke
  Admin** (admin konfirmasi penerimaan di dashboard) atau **QRIS**
  (klaim "Saya Sudah Bayar" + verifikasi admin; QR merchant asli
  yang sama dengan checkout jasa — rekening dummy lama dibuang).
- **`terbayar_ditahan`**: uang ditahan SEWAAN sampai serah terima
  kunci, lalu admin meneruskan ke pemilik (tunai/transfer) dipotong
  biaya bertingkat sama (≤500rb: 20rb; 500rb–1jt: 30rb; >1jt:
  50rb), tercatat catatan pencairan. Sudah bayar tapi deal batal →
  refund penuh tercatat.
- Jalur langsung tanpa survei tetap ada. Status jelas kedua sisi:
  menunggu survei / survei dijadwalkan / cocok-menunggu pembayaran /
  menunggu konfirmasi admin / terbayar ditahan SEWAAN / selesai /
  batal. Baris lama alur lama (sudah bayar) tetap tertangani.
- Keamanan: `kontrakan_transition` kini memakai `auth.uid()`
  (p_actor_id hanya cadangan) — tidak bisa lagi mengaku admin.
- Panduan pelanggan + mitra ditulis ulang ke alur baru (survei
  gratis, tunai ke admin, ditahan sampai kunci, pemilik
  terverifikasi KTP).
- Bukti: Postgres lokal 20/20 (survei tanpa bayar, cocok, klaim
  QRIS, konfirmasi hanya admin, tunai hanya admin, pencairan hanya
  setelah terbayar, refund tercatat, legacy, p_actor_id palsu
  ditolak). Test 342/342, analyze 0/0.

Perintah database untuk Riki (0033–0037 berurutan, yang sudah ada
dilewati — menggantikan perintah 0036):

```bash
bash supabase/run-push-0037.sh
```

---

## Tambahan: tunai langsung ke pemilik saat serah terima kunci (Riki 18:40 WIB)

Paket kepercayaan kontrakan dikunci penuh: "kita coba di lapangan
metode darimu". Pilihan bayar setelah survei cocok kini tiga:
(a) tunai ke admin ditahan, (b) QRIS ditahan, (c) tunai langsung
ke pemilik saat serah terima kunci.

- **Migrasi 0038**: kolom konfirmasi dua pihak + foto serah
  terima + verifikasi admin + pelunasan fee. Penyewa konfirmasi
  "Saya sudah bayar tunai ke pemilik", pemilik konfirmasi "Saya
  sudah terima uang dan serahkan kunci", foto serah
  terima/kwitansi diunggah dari lokasi (kamera). Dua konfirmasi +
  foto -> `menunggu_verifikasi_serah_terima`; admin verifikasi
  dari dashboard (melihat foto + status konfirmasi) -> `selesai`.
  Satu pihak saja menggantung — admin menengahi via chat.
- **Biaya layanan pemilik** (20/30/50rb) dibayar ke admin maks
  1x24 jam sejak verifikasi; lewat tenggat listing pemilik
  dibekukan server (tidak tampil publik, tidak bisa dipesan)
  sampai admin mencatat pelunasan (`fee_lunas`). Pemilik melihat
  tenggat + peringatan beku di kartu pesanannya.
- **Batas tegas**: (c) hanya setelah survei cocok; sekali jalur
  (c) dimulai jalur (a)/(b) + batal tertutup (anti bayar ganda).
  Tanpa uang ditahan = tanpa refund SEWAAN, disampaikan jujur di
  panduan kedua sisi + halaman bayar: perlindungan berupa
  pencegahan (survei dulu, tukar uang-kunci bersamaan, tercatat,
  pemilik terverifikasi KTP). Pembayaran sebelum survei/tanpa
  catatan aplikasi bukan transaksi SEWAAN, tidak dilindungi.
- Status membedakan jalur bayar (Tunai ke admin / QRIS / Tunai
  langsung ke pemilik) dan status biaya layanan pemilik.
- Bukti: Postgres lokal 18/18 (satu pihak tidak menyelesaikan;
  dua konfirmasi + foto -> verifikasi; verifikasi admin ->
  selesai; fee lewat 24 jam -> listing beku, lunas -> cair;
  direct tanpa survei ditolak; refund jalur (c) ditolak).
  Test 345/345, analyze 0/0.

Perintah database untuk Riki (0033–0038 berurutan, yang sudah ada
dilewati — menggantikan perintah 0037):

```bash
bash supabase/run-push-0038.sh
```

---

## Koreksi final: tunai ke admin DIHAPUS (Riki 18:53 WIB)

Operasi SEWAAN online — admin tidak mengumpulkan uang tunai
fisik. Jalur pembayaran kontrakan FINAL dua saja:
(a) **QRIS ditahan SEWAAN** sampai serah terima kunci, diteruskan
ke pemilik dikurangi biaya bertingkat, refund penuh bila deal
batal; (b) **tunai langsung ke pemilik saat serah terima kunci,
disaksikan online** (dua konfirmasi + foto + verifikasi admin,
fee pemilik maks 1x24 jam, listing beku sampai lunas, tanpa
refund SEWAAN). Bagian "tunai ke admin" pada dua bagian laporan
di atas tidak berlaku lagi.

0037/0038 belum ter-push ke cloud (cloud baru 0033–0035), jadi
keduanya disunting langsung: tidak ada `tunai_admin` di database,
aplikasi, maupun panduan. Admin tidak bisa mengonfirmasi
pembayaran tanpa klaim QRIS (terbukti Postgres lokal). Label
wilayah kampung di Pendaftaran Mitra admin ikut ronde ini.
Test 345/345, analyze 0/0. Perintah database tetap:

```bash
bash supabase/run-push-0038.sh
```

---

## Tambahan: tenggat biaya layanan pemilik 3 hari, bisa diatur admin (Riki 19:06 WIB)

- Migrasi 0039: `platform_settings.kontrakan_fee_grace_days`
  (awal 3), kolom `fee_due_at` di-snapshot saat verifikasi serah
  terima (memperketat pengaturan tidak mengubah tenggat pesanan
  berjalan). Lewat `fee_due_at` belum lunas -> listing dibekukan;
  admin mencatat pelunasan -> tampil lagi.
- Admin Dashboard → Kontrakan: kartu pengaturan tenggat (hari)
  untuk diperketat nanti tanpa APK baru.
- Pemilik melihat nominal + tenggat di kartu pesanan; pengingat
  lokal terjadwal 1 hari sebelum tenggat (keterbatasan tanpa FCM
  sama seperti pengingat survei).
- Panduan mitra menyesuaikan: maks 3 hari.
- Bukti: Postgres lokal 7/7 (awal 3, snapshot +3 hari, pengaturan
  diubah tidak menggeser snapshot, lewat tenggat beku, lunas
  cair). Test 345/345, analyze 0/0.

Perintah database untuk Riki (0033–0039):

```bash
bash supabase/run-push-0039.sh
```

---

## Ronde perbaikan kecil (Riki 20:48 WIB)

- Jadwal tampil Indonesia ramah warga di semua layar (daftar
  pesanan mitra, detail mitra, detail pelanggan, daftar pesanan
  pelanggan, admin): "Sabtu, 12 Des 2026 • 09.00 WIB" mengikuti
  zona perangkat (WIB/WITA/WIT). Tidak ada lagi ISO mentah.
- Label bayar "cash/qris" -> "Tunai/QRIS" di tempat yang sama.
- Header kartu ORDERAN BARU tidak tumpang tindih lagi
  ("SEWAAN MITRA" satu baris + ORDERAN BARU).
- Nama pelanggan generik: akar masalah ketemu — aplikasi membaca
  customer_profiles.full_name yang kolomnya tidak pernah ada.
  Migrasi 0040 RPC booked_customer_names (hanya id+nama, hanya
  pelanggan mitra pemanggil); terbukti Postgres lokal 2/2.
- Checkout: "Biaya layanan Rp0", total pasti (bukan "Minimal"),
  "Harga sudah termasuk semuanya".
- Test 349/349, analyze 0/0. Perintah database: run-push-0040.sh
  (0033–0040).

---

## Fitur: rekening pencairan mitra + antrean pencairan admin (Riki 20:57 WIB)

- Migrasi 0041: `partner_payout_accounts` (bank/e-wallet
  DANA/OVO/GoPay/ShopeePay, nomor, nama pemilik sesuai KTP) +
  jejak perubahan; RLS hanya admin + mitra pemilik. Pemilik
  kontrakan memakai profil mitra yang sama.
- Antrean Pencairan admin (Dashboard -> Antrean Pencairan):
  jasa QRIS selesai terkonfirmasi (nominal partner_amount) +
  kontrakan QRIS ditahan/deal (owner_amount, sudah dikurangi
  biaya bertingkat); tujuan siap salin; "Tandai Sudah
  Ditransfer" sekali saja (RPC admin_mark_booking_payout;
  kontrakan tetap dana_diteruskan). Tunai tidak masuk antrean.
- Lonceng admin saat pesanan QRIS selesai + saat kontrakan
  terbayar ditahan; ketuk -> Antrean Pencairan. Transfer manual
  di detik yang sama setelah konfirmasi.
- Mitra melihat status pencairan di detail pesanan (menunggu /
  sudah cair + waktu).
- Bukti Postgres lokal 10/10 (RLS rekening, lonceng, tandai
  sekali, tunai ditolak, QRIS belum terkonfirmasi ditolak).
  Test 350/350, analyze 0/0. Perintah: run-push-0041.sh
  (0033–0041). Ronde perbaikan kecil ikut build yang sama.

Koreksi 0041 (21:36 WIB): penerapan pertama gagal di cloud —
tabel partner_payout_accounts sudah ada sejak migrasi 0005
(partner_id, bank_code, account_holder_name). 0041 dikoreksi
in-file memakai tabel lama (tambah kolom method + indeks unik
partner_id; RLS 0005 dipertahankan), aplikasi menyesuaikan nama
kolom. Terbukti Postgres lokal dengan tabel 0005 lebih dulu:
8/8, termasuk 0041 aman dijalankan ulang.

Koreksi tombol konfirmasi pin (temuan live Riki 22:23 WIB):
tombol "Ya, ini rumah saya" ter-render di bawah peta konfirmasi,
tetapi dua peta bertumpuk (picker 220 + konfirmasi 300) di dalam
ListView menelan gestur gulir sehingga tombol praktis tidak
terjangkau. Baris tombol kini tampil di atas DAN di bawah peta
konfirmasi. Widget test checkout membuktikan tombol tampil 2x
dan ketukan mengonfirmasi pin.

---

## Fitur: konfirmasi tunai dua pihak (Riki 22:52 WIB)

- Migrasi 0042: stempel konfirmasi mitra/pelanggan di payments,
  RPC confirm_cash_payment (urutan bebas; keduanya -> paid +
  Lunas; satu pihak -> lonceng pihak lain; berlaku surut
  termasuk pesanan lama unpaid) + admin_mark_cash_paid (catatan
  wajib, tercatat siapa+kapan). Server menolak QRIS, belum
  selesai, bukan pemilik, lunas kedua. Guard payments dilewati
  lewat flag internal seperti pola 0003.
- Detail pesanan mitra: "Uang tunai sudah diterima"; pelanggan:
  "Saya sudah bayar tunai"; status menunggu terlihat kedua pihak.
- Admin Pembayaran: status konfirmasi + "Tandai Lunas manual".
- Dompet Mitra: Penghasilan hanya pembayaran Lunas; tunai
  menunggu konfirmasi tampil terpisah.
- Bukti Postgres lokal 10/10 (dengan guard payments ditiru).
  Test 352/352, analyze 0/0. Perintah: run-push-0042.sh.

---

## Fitur: pemberitahuan pembaruan di dalam aplikasi (Riki 12 Des 00:00 WIB)

- Migrasi 0043: platform_settings app_update_consumer_build /
  partner_build (baseline 2 = APK rilis ini, tanpa pengingat
  palsu), app_update_mandatory, app_update_message.
- Aplikasi build 2 (pubspec 0.3.0+2, konstanta appBuildNumber
  wajib naik tiap rilis). Beranda kedua APK memeriksa server;
  build lebih baru -> dialog "Ada pembaruan SEWAAN" + "Unduh
  pembaruan" ke tautan stabil aplikasi itu; "Nanti saja"
  diingatkan lagi paling cepat besok. Wajib: dialog tidak bisa
  ditutup, dengan penjelasan jujur (tidak mengunci total).
- Admin Dashboard -> Pembaruan Aplikasi: atur build terbaru per
  aplikasi, wajib/tidak, pesan.
- Test 353/353, analyze 0/0. Perintah: run-push-0043.sh.

---

## Fitur: pencocokan gender Urut/Pijit (Riki 12 Des 02:01 WIB)

- Migrasi 0044: users.gender, partner_profiles.
  accepted_customer_gender (default 'all' — mitra lama tidak
  berubah), services.gender_match_required (aktif hanya
  urut-pijit; umum untuk layanan sensitif lain). Trigger server
  menolak pesanan tidak cocok + gender belum diisi, pesan ramah
  warga. View publik menambah accepted_customer_gender di akhir.
- Profil Mitra: "Menerima pelanggan Urut/Pijit: Laki-laki saja /
  Perempuan saja / Semua". Profil pelanggan: Jenis kelamin
  (hanya pencocokan, tidak publik). Detail Urut/Pijit: hanya
  mitra cocok yang tampil, label "Khusus pelanggan perempuan/
  laki-laki", kartu penjelasan + pengisian bila belum diisi.
- Build aplikasi naik ke 3 (0.3.0+3). Angka server pembaruan
  TIDAK dinaikkan sendiri — keputusan admin/Riki (laporkan: 3).
- Bukti Postgres lokal 5/5. Test 354/354, analyze 0/0.
  Perintah: run-push-0044.sh.

---

## Koreksi: tombol konfirmasi pin tak terlihat (video Riki 12 Des 02:08 WIB)

- Akar masalah TERBUKTI dari test tema asli: minimumSize
  Size.fromHeight(56) = lebar TAK HINGGA. OutlinedButton "Hapus
  pin" di baris Row tanpa Expanded menerima constraints lebar
  tak hingga -> layout gagal -> seluruh baris tombol tidak
  ter-render (area gelap kosong di video). Bukan sekadar warna.
- Perbaikan: semua Size.fromHeight di tema + checkout + profil
  -> Size(0, tinggi). Tema FilledButton global eksplisit Emerald
  #006B4F/teks putih kedua mode. Tombol pin: warna eksplisit,
  ikon+teks putih, tinggi min 56; "Hapus pin" garis+teks
  Mint/Emerald jelas kedua mode. Peta konfirmasi 300 -> 240.
- Test baru mode terang+gelap tema asli: warna efektif tombol,
  kontras putih/Emerald lolos AA, tinggi nyata >= 56.
- Digabung ronde gender; build gender #48854294576 dibatalkan.
  Build aplikasi 4 (0.3.0+4); angka server pembaruan TIDAK
  dinaikkan sendiri (siapkan 4 untuk admin/Riki).

---

## Fitur: foto profil mitra (Riki 12 Des 14:02 WIB)

- Migrasi 0045: view publik menambah avatar_url (dari
  users.avatar_url, bucket avatars publik yang sudah ada).
- Profil Mitra: pasang/ganti/hapus foto (galeri/kamera),
  pengingat bila belum terisi. Pendaftaran: foto dianjurkan,
  tidak menghalangi (default, disampaikan ke Riki).
- Tampil: daftar mitra per layanan, detail mitra, daftar chat;
  tanpa foto = inisial nama lingkaran emerald. Admin Verifikasi
  Mitra melihat foto untuk mencocokkan KTP.
- Build 5 (0.3.0+5); angka server pembaruan disiapkan 5, tidak
  dinaikkan sendiri. Test 357/357, analyze 0/0.
  Perintah: run-push-0045.sh.

---

## Katalog: Ngantri Obat + Disuruh Apa Aja (Riki 12 Des 14:18 WIB)

- Migrasi 0046 data server saja, TIDAK perlu unduh APK.
  Kategori Kebutuhan Harian: Ngantri Obat Rp25.000/antrian,
  Disuruh Apa Aja Rp20.000/tugas, aktif, harga patokan bisa
  diubah admin. Perintah gabungan: run-push-0046.sh (sekalian
  0045 foto mitra bila belum jalan).

---

## Katalog: Jaga Lansia (Riki 12 Des 14:33 WIB)

- Migrasi 0047 data server, tanpa unduh APK. Kategori Rumah
  Tangga, patokan default Rp150.000/hari (bisa diubah admin),
  deskripsi: menemani dan membantu kebutuhan harian lansia di
  rumah. Perintah gabungan sekali: run-push-0047.sh.

---

## Katalog: Bekam (Riki 12 Des 14:57 WIB)

- Migrasi 0048 data server, tanpa unduh APK. Kategori
  Kecantikan (sekelompok Urut/Pijit), patokan default
  Rp100.000/sesi bisa diubah admin, deskripsi terapi bekam
  panggilan peralatan steril. gender_match_required aktif —
  pencocokan gender sama seperti Urut/Pijit.
  Perintah gabungan sekali: run-push-0048.sh.

---

## Kartu kreator pendukung ibas1986 (Riki 12 Des 15:12 WIB)

- Foto pilihan kreator sendiri sebagai aset aplikasi
  assets/creator/ibas1986.jpg; kartu di Beranda pelanggan +
  MITRA: foto lingkaran, ibas1986, @indrabastian15, tulisan
  pendukung sopan, ketuk membuka TikTok-nya.
- Perlu unduh APK baru (aset aplikasi): build 6 (0.3.0+6),
  angka server pembaruan disiapkan 6, tidak dinaikkan sendiri.

---

## ANTREAN TERKUNCI: Laundry Antar Jemput (Riki 12 Des 15:55 WIB)

Masuk antrean SETELAH ronde berjalan (foto profil mitra +
Ngantri Obat/Disuruh Apa Aja/Jaga Lansia/Bekam + banner kreator
ibas1986) selesai dan terverifikasi. JANGAN mulai sebelum ronde
itu beres. Rancangan sederhana terkunci:

- Pelanggan: pilih Laundry, perkiraan berat, pilihan parfum,
  jam penjemputan; status Dijemput -> Ditimbang -> Dicuci ->
  Disetrika -> Diantar Kembali; foto timbangan + foto pakaian
  sebelum dicuci; bayar tunai/QRIS setelah pakaian kembali.
- Mitra laundry (ibu laundry rumahan dicari Riki di Sewan):
  terima pesanan, label kantong nama pelanggan, unggah foto
  timbangan + pakaian, tandai selesai cuci+setrika.
- Mitra antar jemput terpisah (bisa mitra Disuruh Apa Aja):
  jemput kantong kotor -> mitra laundry; antar bersih kembali;
  upah antar jemput tercatat terpisah dan utuh (contoh
  Rp10.000, patokan bisa diatur admin).
- Nilai jual: antar jemput, timbangan transparan berfoto,
  label anti tertukar, garansi 7 hari.
- Paket langganan + layanan kilat MENYUSUL setelah mitra
  laundry pertama ada; jangan bangun sekarang.
- Estimasi sekitar satu hari pengerjaan setelah ronde berjalan.
  Laporkan ke WhatsApp saat mulai dan saat selesai.

---

## REKAP KUNCI 12 Des 16:12 WIB (semua bahasan hari ini)

1. Foto profil mitra — SELESAI build 6 terverifikasi
   (daftar/detail mitra + chat + Verifikasi Mitra; detail
   pesanan pelanggan memang tidak menampilkan mitra).
2. Empat layanan baru data server — migrasi 0046-0048 siap,
   menunggu Riki menjalankan run-push-0048.sh; tanpa unduh APK
   untuk kategori. Bekam + pencocokan gender.
3. Banner kreator ibas1986 — SELESAI build 6 terverifikasi.
4. Laundry Antar Jemput — setelah ronde berjalan, sesuai
   ALUR-DAN-SOP-LAUNDRY-SEWAAN-2026-12-12.md (berat minimum
   2 kg, jadwal jemput tetap pagi/sore, pakaian satuan per
   potong, label anti tertukar, garansi 7 hari).
5. Aturan kurir laundry: kurir sama jemput+antar balik satu
   paket; upah cair per tugas selesai, ongkos dibayar di muka;
   upah laundry cair setelah pelanggan konfirmasi puas; menolak
   antar balik tanpa alasan = upah antar balik hangus untuk
   kurir pengganti + dialihkan + tercatat, berulang sanksi SOP;
   sakit/motor rusak lapor aplikasi = dialihkan tanpa sanksi.
6. Harga: mitra menentukan tarif sendiri; patokan admin hanya
   panduan, bisa diubah tanpa unduh APK. Upah utuh.
7. NEGO: dibahas dengan pagar, BELUM diperintah bangun —
   jangan bangun sebelum perintah Riki.

---

## ANTREAN SETELAH LAUNDRY: model jemput-proses-antar (Riki 12 Des 16:17 WIB)

Diterapkan juga ke tiga layanan, antre setelah fitur laundry:
(4) Servis elektronik kecil — barang rusak dijemput, diperbaiki
teknisi, diantar kembali, foto kondisi awal.
(7) Belanja pasar dan titip beli — daftar belanja pelanggan,
foto struk belanja, diantar ke rumah.
(8) Antar obat dan dokumen — melengkapi Ngantri Obat, foto
serah terima.
Aturan kurir sama: satu paket jemput+antar balik, upah cair per
tugas, menolak tanpa alasan hangus + sanksi.
Layanan lain (cuci sepatu/tas, setrika saja, jahit/permak, cuci
karpet/sofa, isi ulang galon/gas): Riki pikirkan dulu — JANGAN
bangun/tambahkan sebelum perintahnya.

---

## Beranda: layanan mendominasi (umpan balik live Riki 12 Des 16:41 WIB)

- Latar gradasi emerald-mint halus terang+gelap.
- Urutan baru: pencarian -> "Pilih Layanan" -> grid kategori
  (ikon lingkaran emerald besar) mendominasi layar pertama ->
  garansi ringkas -> kartu kreator ringkas (foto kecil, satu
  baris pendukung, tombol Lihat TikTok) -> Pengaduan/Bantuan.
- Test render tema asli terang+gelap kartu ringkas; golden
  garansi diperbarui. Build 7 (0.3.0+7), angka server
  pembaruan disiapkan 7, tidak dinaikkan sendiri.

---

## Fitur Laundry Antar Jemput v1 (Riki 17:24 WIB, mulai setelah Beranda beres)

- Migrasi 0049: laundry_orders + RPC laundry_transition
  (claim kurir, foto wajib tiap serah terima, timbang berat
  asli -> jumlah, status Dijemput->Ditimbang->Dicuci->
  Disetrika->Siap Antar->Diantar Kembali->Selesai, konfirmasi
  pelanggan, tolak antar balik darurat tanpa sanksi / tanpa
  alasan hangus tercatat, admin cairkan upah per tugas +
  upah laundry setelah konfirmasi). Berat min 2 kg server,
  ongkos patokan admin platform_settings, label kode pesanan.
- Aplikasi: pelanggan pilih mitra laundry (foto/rating/harga)
  + parfum + jam pagi/sore + alamat; mitra tugas laundry/kurir
  foto kamera; admin pantau + cairkan. Entri Beranda kedua APK
  + Admin Dashboard.
- Bukti Postgres lokal 8/8. Build 8 (0.3.0+8), angka server
  pembaruan disiapkan 8. Perintah: run-push-0049.sh.
- Jujur v1: pembayaran tunai/QRIS dicatat admin menandai cair
  (belum escrow otomatis); pakaian satuan per potong dicatat
  lewat chat/notes menyusul bila mitra pertama ada.

## Empat slot jemput laundry (Riki 17:29 WIB)

Pagi 07.00-09.00, Siang 10.00-12.00, Sore 13.00-15.00, Petang
16.00-18.00 WIB (migrasi 0050 + pilihan slot aplikasi; pagi
ditutup malam sebelumnya = tanggal besok, slot lain hari ini
bila belum mulai). RPC laundry_couriers_online untuk cek kurir
online. Mitra laundry pertama sudah didapat Riki (nama belum
disebut). Aturan rute gabungan/label terpisah/peta/ETA/live
tercatat; v1 memakai alamat + status, peta live menyusul ronde
peta. Build 9 (0.3.0+9), perintah run-push-0050.sh.

## Aturan kantong berlabel di aplikasi (Riki 17:31 WIB)

Panduan pelanggan saat memesan + layar tugas mitra: pelanggan
siapkan kantong sendiri; kurir bawa label+spidol/stiker, tulis
nama+nomor pesanan, tempel di depan pelanggan saat jemput,
foto bersama timbangan; mitra laundry jaga label selama cuci,
pakai label sama saat kemas kembali; kantong khusus SEWAAN
menyusul bila ada pemasukan. Build 10 (0.3.0+10).

## Perbaikan 0050 (kegagalan live Riki 18:24 WIB)

0049 berhasil di cloud; 0050 gagal: enum partner_verification
tidak punya 'approved' — nilai benar 'verified' (0001).
0050 dikoreksi (belum pernah diterapkan), bukti lokal enum
asli lulus. Empat slot BELUM aktif di server sebelum Riki
mengulang run-push-0050.sh.

## Beranda seimbang (Riki 18:46 WIB)

Kartu kreator ringkas naik tepat di bawah pencarian (terlihat
tanpa gulir jauh); kartu layanan ukuran wajar (ikon lebih
kecil, grid aspect 0.95) mudah diketuk/dipindai; layanan tetap
di depan tapi tidak raksasa. Build 11 (0.3.0+11), angka server
disiapkan 11.

## Layanan Kurir Laundry Antar Jemput (Riki 19:46 WIB)

Migrasi 0051: slug kategori Kurir diperbaiki 'Laundry'->'kurir'
(bila aman), layanan 'Kurir Laundry Antar Jemput' aktif di
kategori Kurir, patokan awal Rp10.000 per tugas (admin bisa
ubah, tarif bayar = tarif mitra). Tampil di pilihan layanan
mitra; tugas diambil di halaman Laundry MITRA. Perintah:
run-push-0051.sh (sekalian menerapkan koreksi 0050).

## Setrika diganti MC Acara (Riki 19:47 WIB)

Migrasi 0052: baris layanan Setrika diubah jadi 'MC Acara',
slug mc-acara, unit per acara, patokan awal Rp300.000/acara
(admin bisa ubah), aktif, id tetap (pesanan lama aman).
Perintah gabungan: run-push-0052.sh (0050 koreksi + 0051
kurir + 0052 MC).
