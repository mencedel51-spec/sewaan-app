// SEWAAN MITRA — Tombol "Chat Pelanggan" di detail pesanan.
//
// Perintah Riki 11 Des 2026 17:09 WIB ("Buatkan sekarang"): mitra
// harus bisa MEMULAI chat ke pelanggan dari detail pesanan, bukan
// hanya membalas dari menu Chat. Tanpa tombol ini aturan
// anti-pesanan-palsu (mitra konfirmasi via chat in-app sebelum
// berangkat) tidak bisa jalan bila pelanggan tidak chat duluan.
//
// Logika murni (tanpa Supabase/widget) supaya bisa diuji unit: kapan
// tombol tampil, dan ke rute thread mana ia membuka. Thread-nya SAMA
// dengan yang dilihat pelanggan (kind 'partner', terikat booking);
// nomor HP/WhatsApp pelanggan TIDAK ditampilkan (keputusan privasi).

import '../booking/order_help.dart';

/// true bila tombol "Chat Pelanggan" harus tampil untuk [status]:
/// pesanan AKTIF (pending/accepted/on_the_way/in_progress) — mitra
/// bisa bertanya sebelum menerima dan wajib konfirmasi sebelum
/// berangkat. Pesanan selesai/ditolak/dibatalkan tidak menampilkan
/// tombol (riwayat chat tetap bisa dibuka dari menu Chat).
bool shouldShowChatCustomerButton(String status) =>
    activeOrderStatuses.contains(status);

/// Rute thread chat mitra untuk satu percakapan (rute yang sama
/// dengan daftar Chat di Beranda mitra).
String partnerChatThreadRoute(String conversationId) =>
    '/partner/chat/$conversationId';
