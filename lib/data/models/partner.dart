// SEWAAN — Model: Partner (gabungan users + partner_profiles + rating).
//
// (P3h — 5 Des 2026): model ini membaca VIEW publik partner_profiles_public
// (0008 C1), BUKAN tabel dasar partner_profiles. View itu SENGAJA tidak
// mengembalikan kolom privat:
//   * TIDAK ADA user_id di output view (S8d menguji ini) — jadi userId
//     di sini NULLABLE: terisi hanya bila JSON berasal dari sumber lain
//     (mis. tabel dasar via admin/service role), null bila dari view.
//     JANGAN mengasumsikan userId selalu ada saat membaca dari view.
//   * TIDAK ADA base_lat/base_lng di output view — yang ada adalah
//     lat_public/lng_public (koordinat DIBULATKAN 2 desimal, 0008:766-767).
//     Field lama baseLat/baseLng DIHAPUS dan diganti latPublic/lngPublic.
//     Nilai ini KASAR (pembulatan) — jangan dipakai untuk navigasi presisi.
// HANYA model/parsing yang diubah; tidak ada logika repository di sini
// (belum ada repository partner yang memakai model ini).
class Partner {
  final String profileId;
  final String? userId;
  final String displayName;
  final String? bio;
  final String verificationStatus;
  final bool isOnline;
  final double ratingAvg;
  final int ratingCount;
  final int totalJobs;
  final double? latPublic;
  final double? lngPublic;

  /// Phase 34 (Radius Layanan Mitra): jarak maksimal orderan yang
  /// mau diterima mitra (km, dari rumahnya). null = tanpa batas.
  /// Dibaca dari view partner_profiles_public (migrasi 0030).
  final double? maxServiceRadiusKm;

  /// 0044: pilihan mitra menerima pelanggan Urut/Pijit
  /// ('all'/'male'/'female').
  final String acceptedCustomerGender;
  final String? avatarUrl;

  /// Jam kerja JSON per hari (0062, tampil via view 0063).
  /// null = belum diatur mitra.
  final String? workHours;

  /// URL publik foto Galeri Hasil Kerja (0062 + view 0063).
  final List<String> galleryUrls;

  const Partner({
    required this.profileId,
    this.userId,
    required this.displayName,
    this.bio,
    this.verificationStatus = 'pending',
    this.isOnline = false,
    this.ratingAvg = 0,
    this.ratingCount = 0,
    this.totalJobs = 0,
    this.latPublic,
    this.lngPublic,
    this.maxServiceRadiusKm,
    this.acceptedCustomerGender = 'all',
    this.avatarUrl,
    this.workHours,
    this.galleryUrls = const [],
  });

  bool get isVerifiedAndOnline => verificationStatus == 'verified' && isOnline;

  factory Partner.fromJson(Map<String, dynamic> json) => Partner(
    profileId: json['id'] as String,
    // user_id TIDAK ADA di view partner_profiles_public — null bila
    // JSON dari view; terisi bila JSON dari tabel dasar / sumber lain.
    userId: json['user_id'] as String?,
    displayName: json['display_name'] as String,
    bio: json['bio'] as String?,
    verificationStatus: json['verification_status'] as String? ?? 'pending',
    isOnline: (json['is_online'] as bool?) ?? false,
    ratingAvg: (json['rating_avg'] as num?)?.toDouble() ?? 0,
    ratingCount: (json['rating_count'] as num?)?.toInt() ?? 0,
    totalJobs: (json['total_jobs'] as num?)?.toInt() ?? 0,
    // View memakai lat_public/lng_public (bulat 2 desimal), BUKAN
    // base_lat/base_lng (kolom privat tabel dasar, tidak di output).
    latPublic: (json['lat_public'] as num?)?.toDouble(),
    lngPublic: (json['lng_public'] as num?)?.toDouble(),
    maxServiceRadiusKm: (json['max_service_radius_km'] as num?)?.toDouble(),
    acceptedCustomerGender:
        json['accepted_customer_gender'] as String? ?? 'all',
    avatarUrl: json['avatar_url'] as String?,
    workHours: json['work_hours'] as String?,
    galleryUrls:
        (json['gallery_urls'] as List?)
            ?.map((e) => e.toString())
            .where((e) => e.isNotEmpty)
            .toList() ??
        const [],
  );
}
