import '../../core/result.dart';
import '../../core/supabase_client.dart';
import '../models/partner.dart';
import '../models/service.dart';
import 'category_repository.dart';

/// Reads the public service catalogue (services) and partners' offers
/// (partner_services). Read-only: prices shown here are for display only;
/// [BookingRepository.createBooking] re-reads the partner price from the
/// server before creating a booking, so a customer can never book at a
/// price tampered with on the client.
class ServiceRepository {
  ServiceRepository();

  final _categories = CategoryRepository();

  /// All active services under a main category (its own services plus those
  /// of its subcategories), cheapest catalogue price first.
  Future<Result<List<Service>>> servicesForMainCategory(String categoryId) async {
    try {
      final subResult = await _categories.subCategories(categoryId);
      final ids = <String>[categoryId];
      switch (subResult) {
        case Ok(:final value):
          ids.addAll(value.map((c) => c.id));
        case Fail(:final message):
          return Fail(message);
      }
      final rows = await SewaanSupabase.client
          .from('services')
          .select()
          .inFilter('category_id', ids)
          .eq('is_active', true)
          .isFilter('deleted_at', null)
          .order('base_price', ascending: true);
      return Ok((rows as List).map((r) => Service.fromJson(r as Map<String, dynamic>)).toList());
    } on Exception catch (e) {
      return Fail('Tidak bisa memuat layanan: $e');
    }
  }

  Future<Result<Service>> serviceById(String serviceId) async {
    try {
      final row = await SewaanSupabase.client.from('services').select().eq('id', serviceId).maybeSingle();
      if (row == null) return const Fail('Layanan tidak ditemukan.');
      return Ok(Service.fromJson(row));
    } on Exception catch (e) {
      return Fail('Tidak bisa memuat layanan: $e');
    }
  }

  /// Available offers for one service, with the service row embedded.
  /// Partner display data is loaded separately from the public
  /// `partner_profiles_public` view (customers only ever see verified
  /// partners there, per the RLS policy on partner_services).
  /// Jarak mitra terverifikasi dari satu titik (Phase 33 — Terdekat).
  /// Memakai RPC `nearest_partners` (migrasi 0011): jarak dihitung
  /// server-side dari koordinat presisi mitra; yang dikembalikan
  /// hanya id mitra + jarak km (koordinat presisi tidak keluar dari
  /// server). Mengembalikan peta id profil mitra -> jarak km.
  /// Mitra yang tidak ada di hasil (belum mengatur lokasi layanan)
  /// tidak masuk peta — pengurutan menaruhnya paling bawah.
  Future<Result<Map<String, double>>> nearestDistances({
    required double latitude,
    required double longitude,
    int limit = 50,
  }) async {
    try {
      final rows = await SewaanSupabase.client.rpc(
        'nearest_partners',
        params: {'p_lat': latitude, 'p_lng': longitude, 'p_limit': limit},
      );
      final distances = <String, double>{};
      for (final row in rows as List<dynamic>) {
        final map = row as Map<String, dynamic>;
        final id = map['id']?.toString();
        final km = (map['distance_km'] as num?)?.toDouble();
        if (id != null && id.isNotEmpty && km != null) {
          distances[id] = km;
        }
      }
      return Result.ok(distances);
    } catch (e) {
      return Result.fail('Tidak bisa menghitung jarak mitra: $e');
    }
  }

  Future<Result<List<PartnerService>>> partnerServicesForService(String serviceId) async {
    try {
      final rows = await SewaanSupabase.client
          .from('partner_services')
          .select('*, services(*)')
          .eq('service_id', serviceId)
          .eq('is_available', true)
          .isFilter('deleted_at', null)
          .order('price', ascending: true);
      final offers = (rows as List).map((r) => PartnerService.fromJson(r as Map<String, dynamic>)).toList();
      if (offers.isEmpty) return Ok(offers);
      final partnerIds = offers.map((o) => o.partnerId).toSet().toList();
      final partners = await _partnersByIds(partnerIds);
      return Ok(offers.map((o) => PartnerService(
            id: o.id,
            partnerId: o.partnerId,
            serviceId: o.serviceId,
            price: o.price,
            description: o.description,
            isAvailable: o.isAvailable,
            service: o.service,
            partner: partners[o.partnerId],
          )).toList());
    } on Exception catch (e) {
      return Fail('Tidak bisa memuat mitra: $e');
    }
  }

  Future<Result<PartnerService>> partnerServiceById(String partnerServiceId) async {
    try {
      final row = await SewaanSupabase.client
          .from('partner_services')
          .select('*, services(*)')
          .eq('id', partnerServiceId)
          .maybeSingle();
      if (row == null) return const Fail('Penawaran mitra tidak ditemukan.');
      final offer = PartnerService.fromJson(row);
      final partners = await _partnersByIds([offer.partnerId]);
      return Ok(PartnerService(
        id: offer.id,
        partnerId: offer.partnerId,
        serviceId: offer.serviceId,
        price: offer.price,
        description: offer.description,
        isAvailable: offer.isAvailable,
        service: offer.service,
        partner: partners[offer.partnerId],
      ));
    } on Exception catch (e) {
      return Fail('Tidak bisa memuat mitra: $e');
    }
  }

  /// Service names for a set of partner-service ids (used by the orders
  /// list, which only stores partner_service_id on the booking).
  Future<Map<String, String>> serviceNamesByPartnerServiceIds(List<String> ids) async {
    if (ids.isEmpty) return {};
    try {
      final rows = await SewaanSupabase.client
          .from('partner_services')
          .select('id, services(name)')
          .inFilter('id', ids);
      final map = <String, String>{};
      for (final row in rows as List) {
        final r = row as Map<String, dynamic>;
        final service = r['services'];
        if (service is Map<String, dynamic> && service['name'] is String) {
          map[r['id'] as String] = service['name'] as String;
        }
      }
      return map;
    } on Exception {
      return {};
    }
  }

  Future<Map<String, Partner>> _partnersByIds(List<String> ids) async {
    if (ids.isEmpty) return {};
    try {
      final rows = await SewaanSupabase.client.from('partner_profiles_public').select().inFilter('id', ids);
      return {
        for (final row in rows as List)
          (row as Map<String, dynamic>)['id'] as String: Partner.fromJson(row),
      };
    } on Exception {
      return {};
    }
  }
}
