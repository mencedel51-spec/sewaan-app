/// Logika murni "Jadwal Hari Ini" (mitra) — tanpa Flutter/Supabase.
///
/// Satu layar mitra berisi semua pesanan mitra hari ini. Pesanan sudah
/// membawa `partner_id` dan `scheduled_at`, jadi penyaringan cukup di
/// kode (tidak butuh kolom/tabel baru untuk jadwal itu sendiri). Nama
/// pelanggan memang butuh migrasi 0018 (RLS `customer_profiles`),
/// lihat `supabase/migrations/0018_partner_booked_customer_names.sql`.
///
/// Semua perbandingan tanggal memakai WIB (UTC+7), bukan zona waktu
/// perangkat atau UTC mentah, supaya pesanan pukul 00.30 WIB tidak
/// salah masuk ke hari sebelumnya.

library;

/// Jumlah jam WIB di depan UTC.
const int wibOffsetHours = 7;

/// Mengubah [dateTime] menjadi waktu WIB (sebagai DateTime naif).
DateTime toWib(DateTime dateTime) =>
    dateTime.toUtc().add(const Duration(hours: wibOffsetHours));

/// Benar bila [a] dan [b] jatuh pada tanggal kalender yang sama di WIB.
bool isSameWibDay(DateTime a, DateTime b) {
  final wa = toWib(a);
  final wb = toWib(b);
  return wa.year == wb.year && wa.month == wb.month && wa.day == wb.day;
}

/// Benar bila [scheduledAt] jatuh pada hari yang sama dengan [now] di WIB.
bool isTodayWib(DateTime scheduledAt, DateTime now) =>
    isSameWibDay(scheduledAt, now);

/// Status yang sudah tidak perlu dikerjakan lagi hari itu: pesanan tetap
/// tampil, tetapi ditandai berbeda (dicoret) di layar.
bool isFinishedBookingStatus(String status) =>
    status == 'completed' || status == 'cancelled';

/// Jam jadwal dalam WIB, format `HH:mm`, mis. `09:30`.
String scheduleTimeLabel(DateTime scheduledAt) {
  final wib = toWib(scheduledAt);
  final hour = wib.hour.toString().padLeft(2, '0');
  final minute = wib.minute.toString().padLeft(2, '0');
  return '$hour:$minute';
}

const List<String> _indonesianMonths = <String>[
  'Jan',
  'Feb',
  'Mar',
  'Apr',
  'Mei',
  'Jun',
  'Jul',
  'Agu',
  'Sep',
  'Okt',
  'Nov',
  'Des',
];

/// Label tanggal hari ini dalam WIB, mis. `10 Des 2026`.
String scheduleDateLabel(DateTime now) {
  final wib = toWib(now);
  return '${wib.day} ${_indonesianMonths[wib.month - 1]} ${wib.year}';
}

/// Nama pelanggan untuk ditampilkan. Bila nama belum bisa dibaca
/// (mis. migrasi 0018 belum di-push ke cloud), tampilkan pengganti
/// yang jelas, bukan id pelanggan.
String customerDisplayName(String? fullName) {
  final name = (fullName ?? '').trim();
  return name.isEmpty ? 'Pelanggan' : name;
}

DateTime? _scheduledAt(Map<String, dynamic> booking) {
  final raw = booking['scheduled_at'];
  if (raw is DateTime) return raw;
  if (raw is String) return DateTime.tryParse(raw);
  return null;
}

/// Menyaring [bookings] menjadi hanya pesanan milik [partnerId] yang
/// dijadwalkan hari ini (WIB, memakai [now] sebagai "sekarang"),
/// diurutkan jam menaik (paling dekat dulu). Pesanan kemarin/besok,
/// pesanan mitra lain, dan baris tanpa `scheduled_at` yang valid
/// tidak ikut. Daftar baru dikembalikan; [bookings] tidak diubah.
List<Map<String, dynamic>> filterPartnerTodayBookings(
  List<Map<String, dynamic>> bookings, {
  required String partnerId,
  required DateTime now,
}) {
  final filtered = bookings.where((booking) {
    if (booking['partner_id']?.toString() != partnerId) return false;
    final scheduledAt = _scheduledAt(booking);
    if (scheduledAt == null) return false;
    return isTodayWib(scheduledAt, now);
  }).toList();
  filtered.sort((a, b) {
    final aAt = _scheduledAt(a)!;
    final bAt = _scheduledAt(b)!;
    return aAt.compareTo(bAt);
  });
  return filtered;
}
