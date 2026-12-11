// SEWAAN — Repository Kontrakan (tabel kontrakan_listings +
// kontrakan_orders, migrasi 0022).
//
// Aturan main:
// - Listing dipasang mitra TERVERIFIKASI (dicek RLS di database);
//   foto diunggah ke bucket publik kontrakan_photos.
// - Order dibuat penyewa dengan snapshot harga + fee berjenjang
//   (kontrakan_fee.dart); penyewa membayar HARGA SEWA saja.
// - Status order HANYA berubah lewat RPC kontrakan_transition()
//   (SECURITY DEFINER di database); repository ini tidak pernah
//   update kolom status langsung.
import 'dart:io';

import 'package:image_picker/image_picker.dart';

import '../../core/errors.dart';
import '../../core/result.dart';
import '../../core/supabase_client.dart';
import '../models/kontrakan_listing.dart';
import '../models/kontrakan_order.dart';
import '../../features/kontrakan/kontrakan_fee.dart';

class KontrakanRepository {
  static const _listingsBucket = 'kontrakan_photos';

  String? get _uid => SewaanSupabase.client.auth.currentUser?.id;

  // ------------------------------------------------------------------
  // Listing: baca
  // ------------------------------------------------------------------

  /// Listing aktif untuk pelanggan (diurutkan terbaru dulu).
  Future<Result<List<KontrakanListing>>> activeListings() async {
    try {
      final rows = await SewaanSupabase.client
          .from('kontrakan_listings')
          .select()
          .eq('is_active', true)
          .order('created_at', ascending: false)
          .limit(100);
      return Ok(
        (rows as List)
            .map(
              (r) => KontrakanListing.fromJson(r as Map<String, dynamic>),
            )
            .toList(),
      );
    } catch (e) {
      return Fail('Tidak bisa memuat kontrakan: $e');
    }
  }

  Future<Result<KontrakanListing>> getListing(String listingId) async {
    try {
      final row = await SewaanSupabase.client
          .from('kontrakan_listings')
          .select()
          .eq('id', listingId)
          .maybeSingle();
      if (row == null) return const Fail('Kontrakan tidak ditemukan.');
      return Ok(KontrakanListing.fromJson(row));
    } catch (e) {
      return Fail('Tidak bisa memuat kontrakan: $e');
    }
  }

  /// Listing milik satu mitra (aktif + nonaktif).
  Future<Result<List<KontrakanListing>>> myListings(
    String partnerId,
  ) async {
    try {
      final rows = await SewaanSupabase.client
          .from('kontrakan_listings')
          .select()
          .eq('owner_id', partnerId)
          .order('created_at', ascending: false);
      return Ok(
        (rows as List)
            .map(
              (r) => KontrakanListing.fromJson(r as Map<String, dynamic>),
            )
            .toList(),
      );
    } catch (e) {
      return Fail('Tidak bisa memuat listing Anda: $e');
    }
  }

  // ------------------------------------------------------------------
  // Listing: tulis (mitra)
  // ------------------------------------------------------------------

  Future<Result<String>> createListing({
    required String partnerId,
    required String title,
    required String description,
    required int price,
    required String pricePeriod,
    required String address,
    required List<String> photos,
    required bool surveyReady,
  }) async {
    try {
      final row = await SewaanSupabase.client
          .from('kontrakan_listings')
          .insert({
            'owner_id': partnerId,
            'title': title.trim(),
            'description': description.trim(),
            'price': price,
            'price_period': pricePeriod,
            'address': address.trim(),
            'photos': photos,
            'survey_ready': surveyReady,
            'is_active': true,
          })
          .select('id')
          .single();
      return Ok(row['id'] as String);
    } catch (e) {
      return Fail(SewaanErrorMessages.from(e));
    }
  }

  Future<Result<void>> updateListing(
    String listingId,
    Map<String, dynamic> patch,
  ) async {
    try {
      await SewaanSupabase.client
          .from('kontrakan_listings')
          .update({...patch, 'updated_at': DateTime.now().toIso8601String()})
          .eq('id', listingId);
      return const Ok(null);
    } catch (e) {
      return Fail('Listing gagal disimpan: $e');
    }
  }

  Future<Result<void>> deleteListing(String listingId) async {
    try {
      await SewaanSupabase.client
          .from('kontrakan_listings')
          .delete()
          .eq('id', listingId);
      return const Ok(null);
    } catch (e) {
      return Fail('Listing gagal dihapus: $e');
    }
  }

  /// Unggah satu foto kontrakan ke bucket kontrakan_photos, di folder
  /// pengguna sendiri (`<uid>/...`). Mengembalikan URL publik.
  Future<Result<String>> uploadPhoto(XFile picked) async {
    try {
      final uid = _uid;
      if (uid == null) return const Fail('Anda harus masuk dulu.');
      final file = File(picked.path);
      final ext = picked.path.split('.').last.toLowerCase();
      final safeExt = ['jpg', 'jpeg', 'png', 'webp'].contains(ext)
          ? ext
          : 'jpg';
      final path =
          '$uid/${DateTime.now().millisecondsSinceEpoch}.$safeExt';
      await SewaanSupabase.client.storage
          .from(_listingsBucket)
          .upload(path, file);
      final url = SewaanSupabase.client.storage
          .from(_listingsBucket)
          .getPublicUrl(path);
      return Ok(url);
    } catch (e) {
      return Fail('Foto gagal diunggah: $e');
    }
  }

  // ------------------------------------------------------------------
  // Order: buat + baca
  // ------------------------------------------------------------------

  /// Buat order escrow: harga + fee di-snapshot dari listing saat ini.
  /// Penyewa membayar [rentAmount] (harga sewa saja); fee dipotong dari
  /// pemilik bila deal terjadi. Status awal: menunggu_bayar.
  Future<Result<KontrakanOrder>> createOrder({
    required KontrakanListing listing,
    required String flow,
  }) async {
    try {
      final uid = _uid;
      if (uid == null) return const Fail('Anda harus masuk dulu.');
      if (!await SewaanSupabase.ensureUserProfile()) {
        return const Fail(
          'Profil akun Anda belum lengkap. Silakan keluar lalu masuk lagi.',
        );
      }
      final fee = kontrakanServiceFee(listing.price);
      final row = await SewaanSupabase.client
          .from('kontrakan_orders')
          .insert({
            'listing_id': listing.id,
            'renter_id': uid,
            'rent_amount': listing.price,
            'service_fee': fee,
            'owner_amount': listing.price - fee,
            'flow': flow,
            // Alur 0037: survei gratis langsung menunggu survei;
            // langsung menunggu bayar. Server (trigger 0037)
            // memaksa nilai yang sama apa pun yang dikirim klien.
            'status': flow == 'survey'
                ? 'menunggu_survei'
                : 'menunggu_bayar',
          })
          .select()
          .single();
      return Ok(KontrakanOrder.fromJson(row));
    } catch (e) {
      return Fail(SewaanErrorMessages.from(e));
    }
  }

  Future<Result<KontrakanOrder>> getOrder(String orderId) async {
    try {
      final row = await SewaanSupabase.client
          .from('kontrakan_orders')
          .select()
          .eq('id', orderId)
          .maybeSingle();
      if (row == null) return const Fail('Pesanan tidak ditemukan.');
      return Ok(KontrakanOrder.fromJson(row));
    } catch (e) {
      return Fail('Tidak bisa memuat pesanan: $e');
    }
  }

  /// Order kontrakan milik penyewa yang login.
  Future<Result<List<KontrakanOrder>>> myOrdersAsRenter() async {
    try {
      final uid = _uid;
      if (uid == null) return const Fail('Anda harus masuk dulu.');
      final rows = await SewaanSupabase.client
          .from('kontrakan_orders')
          .select()
          .eq('renter_id', uid)
          .order('created_at', ascending: false)
          .limit(100);
      return Ok(
        (rows as List)
            .map((r) => KontrakanOrder.fromJson(r as Map<String, dynamic>))
            .toList(),
      );
    } catch (e) {
      return Fail('Tidak bisa memuat pesanan kontrakan: $e');
    }
  }

  /// Order untuk listing milik satu mitra (semua status).
  Future<Result<List<KontrakanOrder>>> ordersForOwner(
    String partnerId,
  ) async {
    try {
      final listings = await SewaanSupabase.client
          .from('kontrakan_listings')
          .select('id')
          .eq('owner_id', partnerId);
      final ids = (listings as List)
          .map((l) => (l as Map<String, dynamic>)['id'] as String)
          .toList();
      if (ids.isEmpty) return const Ok([]);
      final rows = await SewaanSupabase.client
          .from('kontrakan_orders')
          .select()
          .inFilter('listing_id', ids)
          .order('created_at', ascending: false)
          .limit(100);
      return Ok(
        (rows as List)
            .map((r) => KontrakanOrder.fromJson(r as Map<String, dynamic>))
            .toList(),
      );
    } catch (e) {
      return Fail('Tidak bisa memuat pesanan kontrakan: $e');
    }
  }

  /// Semua order kontrakan (admin).
  Future<Result<List<KontrakanOrder>>> allOrders() async {
    try {
      final rows = await SewaanSupabase.client
          .from('kontrakan_orders')
          .select()
          .order('created_at', ascending: false)
          .limit(200);
      return Ok(
        (rows as List)
            .map((r) => KontrakanOrder.fromJson(r as Map<String, dynamic>))
            .toList(),
      );
    } catch (e) {
      return Fail('Tidak bisa memuat pesanan kontrakan: $e');
    }
  }

  /// Semua listing kontrakan (admin).
  Future<Result<List<KontrakanListing>>> allListings() async {
    try {
      final rows = await SewaanSupabase.client
          .from('kontrakan_listings')
          .select()
          .order('created_at', ascending: false)
          .limit(200);
      return Ok(
        (rows as List)
            .map(
              (r) => KontrakanListing.fromJson(r as Map<String, dynamic>),
            )
            .toList(),
      );
    } catch (e) {
      return Fail('Tidak bisa memuat listing kontrakan: $e');
    }
  }

  /// Nama tampilan pemilik listing (untuk admin: siapa yang menerima dana).
  Future<Result<Map<String, String>>> partnerNames(
    List<String> partnerIds,
  ) async {
    if (partnerIds.isEmpty) return Result.ok(<String, String>{});
    try {
      final rows = await SewaanSupabase.client
          .from('partner_profiles')
          .select('id, display_name')
          .inFilter('id', partnerIds);
      final names = <String, String>{};
      for (final row in rows as List<dynamic>) {
        final map = row as Map<String, dynamic>;
        final id = map['id']?.toString();
        final name = (map['display_name']?.toString() ?? '').trim();
        if (id != null && id.isNotEmpty && name.isNotEmpty) {
          names[id] = name;
        }
      }
      return Result.ok(names);
    } catch (e) {
      return Result.fail('Nama pemilik tidak bisa dimuat: $e');
    }
  }

  /// Nama penyewa (untuk admin: siapa yang menerima refund).
  Future<Result<Map<String, String>>> renterNames(
    List<String> userIds,
  ) async {
    if (userIds.isEmpty) return Result.ok(<String, String>{});
    try {
      final rows = await SewaanSupabase.client
          .from('customer_profiles')
          .select('user_id, full_name')
          .inFilter('user_id', userIds);
      final names = <String, String>{};
      for (final row in rows as List<dynamic>) {
        final map = row as Map<String, dynamic>;
        final id = map['user_id']?.toString();
        final name = (map['full_name']?.toString() ?? '').trim();
        if (id != null && id.isNotEmpty && name.isNotEmpty) {
          names[id] = name;
        }
      }
      return Result.ok(names);
    } catch (e) {
      return Result.fail('Nama penyewa tidak bisa dimuat: $e');
    }
  }

  // ------------------------------------------------------------------
  // Order: perubahan status — HANYA lewat RPC kontrakan_transition().
  // ------------------------------------------------------------------

  Future<Result<void>> transition({
    required String orderId,
    required String toStatus,
    String? note,
  }) async {
    try {
      final uid = _uid;
      if (uid == null) return const Fail('Anda harus masuk dulu.');
      await SewaanSupabase.client.rpc(
        'kontrakan_transition',
        params: {
          'p_order_id': orderId,
          'p_to_status': toStatus,
          'p_actor_id': uid,
          'p_note': note,
        },
      );
      return const Ok(null);
    } catch (e) {
      return Fail(SewaanErrorMessages.from(e));
    }
  }

  /// Usulkan jadwal survei (penyewa atau pemilik, migrasi 0035).
  /// Usulan baru mengosongkan kesepakatan lama; pihak lain yang
  /// menyetujui atau mengusulkan balasan.
  /// Foto serah terima kunci / kwitansi jalur tunai ke pemilik
  /// (migrasi 0038): unggah dulu via uploadPhoto, lalu catat URL.
  Future<Result<void>> setHandoverPhoto({
    required String orderId,
    required String photoUrl,
  }) async {
    try {
      if (_uid == null) return const Fail('Anda harus masuk dulu.');
      await SewaanSupabase.client.rpc(
        'kontrakan_set_handover_photo',
        params: {'p_order_id': orderId, 'p_photo_url': photoUrl},
      );
      return const Ok(null);
    } catch (e) {
      return Fail(SewaanErrorMessages.from(e));
    }
  }

  Future<Result<void>> proposeSurveySchedule({
    required String orderId,
    required DateTime at,
  }) async {
    try {
      if (_uid == null) return const Fail('Anda harus masuk dulu.');
      await SewaanSupabase.client.rpc(
        'kontrakan_survey_schedule',
        params: {
          'p_order_id': orderId,
          'p_action': 'propose',
          'p_at': at.toUtc().toIso8601String(),
        },
      );
      return const Ok(null);
    } catch (e) {
      return Fail(SewaanErrorMessages.from(e));
    }
  }

  /// Setujui usulan jadwal survei dari pihak lain (migrasi 0035).
  Future<Result<void>> approveSurveySchedule({
    required String orderId,
  }) async {
    try {
      if (_uid == null) return const Fail('Anda harus masuk dulu.');
      await SewaanSupabase.client.rpc(
        'kontrakan_survey_schedule',
        params: {'p_order_id': orderId, 'p_action': 'approve'},
      );
      return const Ok(null);
    } catch (e) {
      return Fail(SewaanErrorMessages.from(e));
    }
  }
}
