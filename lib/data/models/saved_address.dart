/// A customer's saved address.
///
/// Stored in the reused `public.addresses` table (created in migration
/// 0001, owner-only RLS in 0002, `landmark` added in 0017). No new table
/// and no additional personal data: only the address text, an optional
/// patokan (landmark) and an optional map pin (lat/lng).
class SavedAddress {
  const SavedAddress({
    required this.id,
    required this.userId,
    required this.label,
    required this.address,
    this.landmark,
    this.lat,
    this.lng,
    this.isDefault = false,
    this.createdAt,
    this.updatedAt,
  });

  factory SavedAddress.fromJson(Map<String, dynamic> json) {
    return SavedAddress(
      id: json['id'] as String? ?? '',
      userId: json['user_id'] as String? ?? '',
      label: json['label'] as String? ?? 'Rumah',
      address: json['address'] as String? ?? '',
      landmark: json['landmark'] as String?,
      lat: (json['lat'] as num?)?.toDouble(),
      lng: (json['lng'] as num?)?.toDouble(),
      isDefault: json['is_default'] as bool? ?? false,
      createdAt: _parseDate(json['created_at']),
      updatedAt: _parseDate(json['updated_at']),
    );
  }

  static DateTime? _parseDate(Object? value) {
    if (value is String && value.isNotEmpty) {
      return DateTime.tryParse(value);
    }
    return null;
  }

  final String id;
  final String userId;
  final String label;
  final String address;
  final String? landmark;
  final double? lat;
  final double? lng;
  final bool isDefault;
  final DateTime? createdAt;
  final DateTime? updatedAt;

  bool get hasPin => lat != null && lng != null;

  Map<String, dynamic> toInsertJson() {
    return <String, dynamic>{
      'user_id': userId,
      'label': label,
      'address': address,
      if (landmark != null && landmark!.trim().isNotEmpty)
        'landmark': landmark!.trim(),
      if (lat != null) 'lat': lat,
      if (lng != null) 'lng': lng,
      'is_default': isDefault,
    };
  }

  Map<String, dynamic> toUpdateJson() {
    final trimmedLandmark = landmark?.trim() ?? '';
    return <String, dynamic>{
      'label': label,
      'address': address,
      'landmark': trimmedLandmark.isEmpty ? null : trimmedLandmark,
      'lat': lat,
      'lng': lng,
      'is_default': isDefault,
    };
  }

  SavedAddress copyWith({
    String? id,
    String? userId,
    String? label,
    String? address,
    String? landmark,
    double? lat,
    double? lng,
    bool? isDefault,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) {
    return SavedAddress(
      id: id ?? this.id,
      userId: userId ?? this.userId,
      label: label ?? this.label,
      address: address ?? this.address,
      landmark: landmark ?? this.landmark,
      lat: lat ?? this.lat,
      lng: lng ?? this.lng,
      isDefault: isDefault ?? this.isDefault,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  SavedAddressFill toCheckoutFill() {
    return SavedAddressFill(
      addressId: id,
      address: address,
      landmark: landmark,
      lat: lat,
      lng: lng,
    );
  }
}

const List<String> savedAddressLabels = <String>['Rumah', 'Kantor', 'Lainnya'];

class SavedAddressFill {
  const SavedAddressFill({
    required this.addressId,
    required this.address,
    this.landmark,
    this.lat,
    this.lng,
  });

  final String addressId;
  final String address;
  final String? landmark;
  final double? lat;
  final double? lng;

  bool get hasPin => lat != null && lng != null;
}

List<SavedAddress> addressesVisibleTo(
  List<SavedAddress> all,
  String ownerId,
) {
  return all.where((address) => address.userId == ownerId).toList();
}

SavedAddress? defaultSavedAddress(List<SavedAddress> addresses) {
  for (final address in addresses) {
    if (address.isDefault) {
      return address;
    }
  }
  return null;
}
