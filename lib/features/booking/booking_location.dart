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

// ---------------------------------------------------------------------------
// ETA mitra (Phase 19, antrean lama item 1).
//
// Layar tracking menampilkan "Mitra sampai sekitar X menit lagi", dihitung
// dari JARAK GARIS LURUS mitra -> pin rumah pelanggan. Ini perkiraan,
// bukan janji: jarak garis lurus selalu lebih pendek dari jarak jalan
// sebenarnya, dan kecepatan adalah asumsi rata-rata motor di kampung.
// ETA hanya ditampilkan bila: status accepted/on_the_way (mitra sedang
// menuju rumah), pin rumah ada, DAN lokasi live mitra ada. Bila salah
// satu tidak ada, ETA disembunyikan — jangan tampilkan angka yang salah.
//

/// Kecepatan rata-rata asumsi untuk ETA: motor di jalan kampung.
const double etaAverageSpeedKmh = 25.0;

/// Menit perkiraan dari jarak (km), dibulatkan ke atas, minimal 1 menit.
int etaMinutesFromKm(double distanceKm) {
  final minutes = distanceKm / etaAverageSpeedKmh * 60;
  final rounded = minutes.ceil();
  return rounded < 1 ? 1 : rounded;
}

/// Label ETA untuk tampilan.
String etaLabel(int minutes) => 'Mitra sampai sekitar $minutes menit lagi';

/// Status yang ETA-nya masih relevan: mitra sedang menuju rumah.
/// in_progress berarti mitra SUDAH sampai (sedang bekerja) — ETA
/// disembunyikan.
bool showEtaForStatus(String status) =>
    status == 'accepted' || status == 'on_the_way';
