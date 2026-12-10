// SEWAAN -- Pengaturan Tampilan (modul admin, migrasi 0016).
// Satu baris (id = 1) dari tabel display_settings: teks banner, teks tombol,
// pengumuman, dan URL gambar banner. Warna dasar dan logo utama TIDAK ada
// di sini -- keduanya tetap dari kode (lib/app/theme.dart, logo di assets).
class DisplaySettings {
  final String bannerTitle;
  final String bannerButtonLabel;
  final String? announcement;
  final String? bannerImageUrl;
  final DateTime? updatedAt;

  const DisplaySettings({
    required this.bannerTitle,
    required this.bannerButtonLabel,
    this.announcement,
    this.bannerImageUrl,
    this.updatedAt,
  });

  // Nilai awal (dipakai bila cloud belum punya baris / sedang offline).
  static const defaults = DisplaySettings(
    bannerTitle: 'Satu aplikasi, semua kebutuhan.',
    bannerButtonLabel: 'Ayu jiihh.., sewa sekarang!',
  );

  bool get hasAnnouncement =>
      announcement != null && announcement!.trim().isNotEmpty;
  bool get hasBannerImage =>
      bannerImageUrl != null && bannerImageUrl!.trim().isNotEmpty;

  factory DisplaySettings.fromJson(Map<String, dynamic> json) {
    String? text(String key) {
      final value = json[key];
      if (value is! String) return null;
      final trimmed = value.trim();
      return trimmed.isEmpty ? null : trimmed;
    }

    return DisplaySettings(
      bannerTitle: text('banner_title') ?? defaults.bannerTitle,
      bannerButtonLabel:
          text('banner_button_label') ?? defaults.bannerButtonLabel,
      announcement: text('announcement'),
      bannerImageUrl: text('banner_image_url'),
      updatedAt: json['updated_at'] is String
          ? DateTime.tryParse(json['updated_at'] as String)
          : null,
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
    'banner_title': bannerTitle,
    'banner_button_label': bannerButtonLabel,
    'announcement': announcement,
    'banner_image_url': bannerImageUrl,
    'updated_at': updatedAt?.toIso8601String(),
  };
}
