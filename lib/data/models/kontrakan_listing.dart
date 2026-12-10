// SEWAAN — Model: KontrakanListing (tabel kontrakan_listings, migrasi 0022).
//
// Listing kontrakan dipasang pemilik (mitra terverifikasi) di SEWAAN MITRA:
// foto, deskripsi lengkap, harga sewa, alamat, siap disurvei atau tidak.
class KontrakanListing {
  final String id;
  final String ownerId;
  final String title;
  final String description;
  final int price;
  final String pricePeriod;
  final String address;
  final List<String> photos;
  final bool surveyReady;
  final bool isActive;
  final DateTime createdAt;

  const KontrakanListing({
    required this.id,
    required this.ownerId,
    required this.title,
    required this.description,
    required this.price,
    required this.pricePeriod,
    required this.address,
    required this.photos,
    required this.surveyReady,
    required this.isActive,
    required this.createdAt,
  });

  /// Label periode harga: "per bulan" / "per tahun".
  String get pricePeriodLabel =>
      pricePeriod == 'tahun' ? 'per tahun' : 'per bulan';

  factory KontrakanListing.fromJson(Map<String, dynamic> json) =>
      KontrakanListing(
        id: json['id'] as String,
        ownerId: json['owner_id'] as String,
        title: json['title'] as String,
        description: (json['description'] as String?) ?? '',
        price: (json['price'] as num).toInt(),
        pricePeriod: (json['price_period'] as String?) ?? 'bulan',
        address: (json['address'] as String?) ?? '',
        photos: (json['photos'] as List?)
                ?.map((e) => e.toString())
                .toList() ??
            const [],
        surveyReady: (json['survey_ready'] as bool?) ?? true,
        isActive: (json['is_active'] as bool?) ?? true,
        createdAt: DateTime.parse(json['created_at'] as String),
      );
}
