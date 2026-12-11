import 'partner.dart';
/// Service catalogue (public.services) and a partner's offer of a service
/// (public.partner_services). The price a customer actually pays is the
/// partner's price in [PartnerService]; [Service.basePrice] is only the
/// catalogue reference price.
class Service {
  const Service({
    required this.id,
    required this.categoryId,
    required this.name,
    required this.slug,
    this.description,
    required this.basePrice,
    this.unitText,
    this.imageUrl,
    this.isActive = true,
    this.genderMatchRequired = false,
  });

  factory Service.fromJson(Map<String, dynamic> json) => Service(
        id: json['id'] as String,
        categoryId: json['category_id'] as String,
        name: json['name'] as String,
        slug: json['slug'] as String,
        description: json['description'] as String?,
        basePrice: (json['base_price'] as num?)?.toInt() ?? 0,
        unitText: json['unit'] as String?,
        imageUrl: json['image_url'] as String?,
        isActive: json['is_active'] as bool? ?? true,
        genderMatchRequired: json['gender_match_required'] as bool? ?? false,
      );

  final String id;
  final String categoryId;
  final String name;
  final String slug;
  final String? description;
  final int basePrice;
  final String? unitText;
  final String? imageUrl;
  final bool isActive;

  /// 0044: layanan sensitif (Urut/Pijit) — pencocokan gender.
  final bool genderMatchRequired;
}

class PartnerService {
  const PartnerService({
    required this.id,
    required this.partnerId,
    required this.serviceId,
    required this.price,
    this.description,
    this.isAvailable = true,
    this.service,
    this.partner,
  });

  /// Parses a row from `partner_services`, optionally with the embedded
  /// `services(...)` row and a [Partner] loaded separately from the public
  /// `partner_profiles_public` view (see ServiceRepository).
  factory PartnerService.fromJson(
    Map<String, dynamic> json, {
    Partner? partner,
  }) {
    final embedded = json['services'];
    return PartnerService(
      id: json['id'] as String,
      partnerId: json['partner_id'] as String,
      serviceId: json['service_id'] as String,
      price: (json['price'] as num?)?.toInt() ?? 0,
      description: json['description'] as String?,
      isAvailable: json['is_available'] as bool? ?? true,
      service: embedded is Map<String, dynamic>
          ? Service.fromJson(embedded)
          : null,
      partner: partner,
    );
  }

  final String id;
  final String partnerId;
  final String serviceId;
  final int price;
  final String? description;
  final bool isAvailable;
  final Service? service;
  final Partner? partner;
}
