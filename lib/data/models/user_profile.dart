// SEWAAN — Model: UserProfile (tabel public.users).
class UserProfile {
  final String id;
  final String role; // customer | partner | admin
  final String fullName;
  final String? phone;
  final String? avatarUrl;
  final bool isActive;

  const UserProfile({
    required this.id,
    required this.role,
    required this.fullName,
    this.phone,
    this.avatarUrl,
    this.isActive = true,
  });

  bool get isAdmin => role == 'admin';
  bool get isPartner => role == 'partner';
  bool get isCustomer => role == 'customer';

  factory UserProfile.fromJson(Map<String, dynamic> json) => UserProfile(
        id: json['id'] as String,
        role: json['role'] as String,
        fullName: json['full_name'] as String,
        phone: json['phone'] as String?,
        avatarUrl: json['avatar_url'] as String?,
        isActive: (json['is_active'] as bool?) ?? true,
      );
}
