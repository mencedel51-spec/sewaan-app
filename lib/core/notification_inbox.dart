// SEWAAN — Kotak masuk notifikasi (Phase 28).
//
// Tabel notifications sudah lama ditulis server (transition_booking /
// admin_set_payment_status), tapi TIDAK PERNAH dibaca aplikasi:
// halaman daftarnya ada (notification_list_page.dart) namun tidak
// punya rute/lonceng, dan tidak ada yang menampilkannya sebagai
// notifikasi lokal. Akibatnya klaim "Mitra dan pelanggan diberi
// tahu" tidak benar dalam praktik — mitra/pelanggan hanya tahu bila
// membuka daftar pesanan.
//
// Helper ini dipakai tiga tempat:
//   1. Lonceng di Beranda (jumlah belum dibaca) — notification_bell.
//   2. Halaman daftar notifikasi (baca + tandai dibaca saat dibuka).
//   3. Polling 30 detik di Beranda pelanggan & mitra — notifikasi
//      baru ditampilkan sebagai notifikasi lokal (bunyi/getar
//      mengikuti kanal masing-masing aplikasi) lalu ditandai dibaca.
//
// RLS: select hanya baris sendiri; update hanya boleh mengubah
// is_read (guard_notifications_update, 0002) — persis yang dipakai
// di sini. Tanpa FCM, notifikasi lokal hanya muncul saat aplikasi
// berjalan — batasan yang sama seperti notifikasi pesanan (Phase 18).
import '../core/supabase_client.dart';

/// Satu baris notifikasi milik pengguna yang masuk.
typedef InboxNotification = Map<String, dynamic>;

/// Ambil notifikasi yang belum dibaca, terbaru dulu (maks 50).
Future<List<InboxNotification>> fetchUnreadNotifications() async {
  final rows = await SewaanSupabase.client
      .from('notifications')
      .select('id, title, body, type, booking_id, created_at')
      .eq('is_read', false)
      .order('created_at', ascending: false)
      .limit(50);
  return List<Map<String, dynamic>>.from(rows as List);
}

/// Jumlah notifikasi belum dibaca (untuk lonceng).
Future<int> fetchUnreadNotificationCount() async {
  final rows = await SewaanSupabase.client
      .from('notifications')
      .select('id')
      .eq('is_read', false)
      .limit(99);
  return (rows as List).length;
}

/// Tandai sudah dibaca. Hanya is_read yang berubah — guard trigger
/// menolak perubahan kolom lain.
Future<void> markNotificationsRead(List<String> ids) async {
  if (ids.isEmpty) return;
  await SewaanSupabase.client
      .from('notifications')
      .update({'is_read': true})
      .inFilter('id', ids);
}

/// Judul + isi untuk notifikasi lokal dari satu baris inbox.
/// Dipisah supaya bisa dites tanpa Supabase.
({String title, String body}) inboxMessageFor(InboxNotification row) {
  final title = (row['title'] as String?)?.trim();
  final body = (row['body'] as String?)?.trim();
  return (
    title: (title == null || title.isEmpty) ? 'Notifikasi SEWAAN' : title,
    body: (body == null || body.isEmpty) ? '' : body,
  );
}

/// Tujuan ketuk notifikasi di daftar (migrasi 0036): notifikasi
/// 'verification' (mitra baru mendaftar) membuka halaman Verifikasi
/// Mitra admin. Tipe lain belum punya tujuan khusus — informatif.
String? notificationTapRoute(String? type) {
  if (type == 'verification') return '/admin/verifikasi-mitra';
  if (type == 'payout') return '/admin/pencairan';
  return null;
}
