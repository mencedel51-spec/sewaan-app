import 'package:shared_preferences/shared_preferences.dart';

/// Pengingat penilaian (Phase 20, antrean lama item 2).
///
/// Aturan (DIKUNCI): bila pelanggan belum memberi penilaian SATU HARI
/// setelah pesanan selesai, kirim SATU pengingat yang lembut — tidak
/// lebih. Pengingat = satu notifikasi lokal (kanal biasa, tanpa bunyi/
/// getar keras) + satu kartu di halaman Pesanan Saya. Begitu pengingat
/// ditampilkan, pesanan itu ditandai terkirim dan TIDAK PERNAH
/// diingatkan lagi, meskipun pelanggan menutup kartu tanpa menilai.
///
/// Waktu selesai diambil dari bookings.completed_at (diisi
/// transition_booking saat status menjadi completed, migrasi 0003) —
/// BUKAN updated_at, supaya perubahan baris lain tidak menggeser
/// pengingat. Bila completed_at null (pesanan lama), tidak ada
/// pengingat — jangan menebak waktu selesai.
///
/// Batasan jujur: pengingat hanya jalan saat aplikasi pelanggan
/// dibuka (halaman Pesanan Saya dimuat). Tanpa FCM, aplikasi yang
/// dimatikan total tidak bisa dibangunkan untuk mengingatkan.

/// True bila pengingat untuk pesanan ini sudah waktunya dikirim:
/// selesai >= 24 jam lalu, belum dinilai, dan belum pernah diingatkan.
bool ratingReminderDue({
  required DateTime? completedAt,
  required bool hasReview,
  required bool reminderSent,
  required DateTime now,
}) {
  if (completedAt == null) return false;
  if (hasReview) return false;
  if (reminderSent) return false;
  return now.difference(completedAt) >= const Duration(hours: 24);
}

String ratingReminderTitle(String bookingCode) =>
    'Boleh minta penilaiannya?';

String ratingReminderBody(String bookingCode) =>
    'Pesanan $bookingCode sudah selesai. Penilaianmu membantu mitra '
    'dipercaya warga Sewan.';

/// Catatan "sudah diingatkan" per pesanan, PERSISTEN (SharedPreferences).
/// Satu daftar ID (maks 200 terakhir) — pola yang sama dengan
/// PartnerNotifiedOrderStore (Phase 18).
class RatingReminderStore {
  static const String key = 'sewaan_rating_reminders_sent';
  static const int maxKeep = 200;

  static Future<List<String>> load() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getStringList(key) ?? const <String>[];
  }

  static Future<void> save(List<String> ids) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(key, ids);
  }

  /// Tandai satu pesanan sebagai sudah diingatkan (idempotent).
  static Future<void> markSent(String bookingId) async {
    final ids = await load();
    if (ids.contains(bookingId)) return;
    final merged = [...ids, bookingId];
    final trimmed = merged.length <= maxKeep
        ? merged
        : merged.sublist(merged.length - maxKeep);
    await save(trimmed);
  }
}
