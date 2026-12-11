// SEWAAN — Tombol Darurat Mitra (Phase 35).
//
// Kuncian Riki 9 Des 2026, 08:35 WIB (poin 12): mitra dalam situasi
// tidak aman di lapangan menekan tombol darurat; admin langsung
// menerima peringatan + lokasi live mitra.
//
// Helper murni (bisa diuji tanpa Supabase). Pengiriman + penyimpanan
// ada di EmergencyAlertRepository; pemberitahuan ke admin dilakukan
// server-side oleh trigger 0031 (bukan dari aplikasi).

/// Tautan Google Maps untuk satu titik (dibuka di aplikasi Maps).
String emergencyMapsUrl(double lat, double lng) =>
    'https://maps.google.com/?q=$lat,$lng';

/// Label status peringatan untuk admin/mitra.
String emergencyAlertStatusLabel(String status) => switch (status) {
      'active' => 'AKTIF',
      'resolved' => 'Selesai',
      _ => status,
    };

/// Waktu peringatan, format Indonesia WIB ("11 Des 08:30").
/// [iso] = created_at dari Supabase (UTC); diubah ke zona waktu HP.
String emergencyAlertTimeText(String iso) {
  final parsed = DateTime.tryParse(iso);
  if (parsed == null) return iso;
  final local = parsed.toLocal();
  const months = [
    'Jan', 'Feb', 'Mar', 'Apr', 'Mei', 'Jun',
    'Jul', 'Agu', 'Sep', 'Okt', 'Nov', 'Des',
  ];
  final day = local.day.toString().padLeft(2, '0');
  final hour = local.hour.toString().padLeft(2, '0');
  final minute = local.minute.toString().padLeft(2, '0');
  return '$day ${months[local.month - 1]} $hour:$minute';
}

/// Pesan konfirmasi sebelum mengirim — ditampilkan di dialog.
/// (Bukan layanan darurat resmi: ini peringatan ke admin SEWAAN.)
const String emergencyConfirmText =
    'Admin SEWAAN akan langsung diberitahu dan menerima lokasimu '
    'saat ini. Gunakan hanya bila kamu dalam situasi tidak aman di '
    'lapangan. Ini bukan panggilan ke polisi/ambulans — bila ada '
    'bahaya langsung, hubungi 110/112 juga.';
