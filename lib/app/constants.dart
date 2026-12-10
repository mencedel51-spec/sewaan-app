// SEWAAN — Konstanta aplikasi (satu tempat, jangan sebar magic string).
class SewaanConstants {
  static const appName = 'SEWAAN';
  static const tagline = 'Satu aplikasi, semua kebutuhan.';
  static const logoAsset = 'assets/logo/logo-sewaan-icon.png';
  static const String splashLogoAsset = 'assets/logo/logo-sewaan-splash.jpg';

  // Peta Rp0: OpenStreetMap (Zero Budget). JANGAN hardcode URL tile di
  // tempat lain — ganti di sini bila penyedia tile berubah.
  static const osmTileUrl = 'https://tile.openstreetmap.org/{z}/{x}/{y}.png';
  static const osmAttribution = '© OpenStreetMap contributors';
  static const osmUserAgent = 'SEWAAN/0.3 (marketplace jasa Indonesia)';
  // Koordinat awal peta: Tangerang (Kampung Sewan, Neglasari).
  static const defaultLat = -6.1541;
  static const defaultLng = 106.6291;

  // Batas operasional (selaras dengan platform_settings di database).
  static const bookingResponseTimeoutMinutes = 15;
  static const disputeWindowHours = 72;
  static const minPayoutAmount = 25000;

  // Label simulasi — wajib tampil di setiap layar pembayaran online.
  static const simulationLabel = 'SIMULASI — bukan transaksi sungguhan';
}
