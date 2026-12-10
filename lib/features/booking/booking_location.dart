// SEWAAN — Logika murni pin lokasi pesanan (tanpa Supabase, bisa diuji).
//
// Pin lokasi di checkout (DIKUNCI Riki 9 Des 2026 05:51 WIB, dikonfirmasi
// 10 Des 2026 17:40 WIB): pelanggan menandai titik rumah di peta saat
// checkout; pin disimpan BERSAMA pesanan (bookings.latitude/longitude,
// migrasi 0021). Pin hanya terlihat pelanggan pemilik, mitra pemilik
// pesanan, dan admin — lewat RLS bookings yang sudah ada; tidak ada
// kebijakan RLS baru untuk kolom ini.

/// True bila kedua koordinat ada (pin lengkap).
bool hasOrderPin(double? latitude, double? longitude) =>
    latitude != null && longitude != null;

/// Tujuan Navigasi Google Maps untuk satu pesanan: "lat,lng" bila pin
/// ada (lebih akurat daripada alamat tertulis); alamat tertulis bila
/// tidak ada pin; null bila keduanya kosong.
String? navigationDestination({
  double? latitude,
  double? longitude,
  required String address,
}) {
  if (hasOrderPin(latitude, longitude)) {
    return '${latitude!.toStringAsFixed(6)},${longitude!.toStringAsFixed(6)}';
  }
  final trimmed = address.trim();
  return trimmed.isEmpty ? null : trimmed;
}

/// Teks pin untuk tampilan, mis. "-6.15410, 106.62910".
String formatPin(double latitude, double longitude) =>
    '${latitude.toStringAsFixed(5)}, ${longitude.toStringAsFixed(5)}';
