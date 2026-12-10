// SEWAAN — Tombol "Butuh Bantuan" di pesanan aktif (Phase 11).
//
// Logika murni (tanpa Supabase/widget) supaya bisa diuji unit: kapan
// tombol tampil, dan ke rute Chat Bantuan mana ia membuka.
//
// Aturan (dikunci Riki 9 Des 08:33 WIB): satu ketukan dari layar
// pesanan AKTIF (pelanggan maupun mitra) langsung membuka Chat Bantuan
// ke admin. Pesanan selesai/batal tidak butuh tombol ini (sudah ada
// Pengaduan); ditolak/sengketa ditangani admin lewat jalur lain.

/// Status pesanan yang masih AKTIF — pelanggan/mitra masih bisa butuh
/// bantuan admin selagi pesanan berjalan.
const activeOrderStatuses = <String>{
  'pending',
  'accepted',
  'on_the_way',
  'in_progress',
};

/// true bila tombol "Butuh Bantuan" harus tampil untuk [status].
bool shouldShowHelpButton(String status) =>
    activeOrderStatuses.contains(status);

/// Rute Chat Bantuan ke admin: pelanggan -> /customer/chat/bantuan
/// (thread support milik konsumen), mitra -> /partner/chat/bantuan
/// (thread support_partner milik mitra, migrasi 0019).
String helpChatRouteFor({required bool isPartner}) =>
    isPartner ? '/partner/chat/bantuan' : '/customer/chat/bantuan';
