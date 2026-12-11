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
