// SEWAAN — Model: Partner (gabungan users + partner_profiles + rating).
class Partner {
  final String profileId;
  final String userId;
  final String displayName;
  final String? bio;
  final String verificationStatus;
  final bool isOnline;
  final double ratingAvg;
  final int ratingCount;
  final int totalJobs;
  final double? baseLat;
  final double? baseLng;

  const Partner({
    required this.profileId,
    required this.userId,
    required this.displayName,
    this.bio,
    this.verificationStatus = 'pending',
    this.isOnline = false,
    this.ratingAvg = 0,
    this.ratingCount = 0,
    this.totalJobs = 0,
    this.baseLat,
    this.baseLng,
  });

  bool get isVerifiedAndOnline => verificationStatus == 'verified' && isOnline;

  factory Partner.fromJson(Map<String, dynamic> json) => Partner(
        profileId: json['id'] as String,
        userId: json['user_id'] as String,
        displayName: json['display_name'] as String,
        bio: json['bio'] as String?,
        verificationStatus: json['verification_status'] as String? ?? 'pending',
        isOnline: (json['is_online'] as bool?) ?? false,
        ratingAvg: (json['rating_avg'] as num?)?.toDouble() ?? 0,
        ratingCount: (json['rating_count'] as num?)?.toInt() ?? 0,
        totalJobs: (json['total_jobs'] as num?)?.toInt() ?? 0,
        baseLat: (json['base_lat'] as num?)?.toDouble(),
        baseLng: (json['base_lng'] as num?)?.toDouble(),
      );
}
