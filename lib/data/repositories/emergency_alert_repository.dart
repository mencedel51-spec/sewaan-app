// SEWAAN — Peringatan darurat mitra (Phase 35).
//
// Tabel partner_emergency_alerts (migrasi 0031). RLS: mitra hanya
// barisnya sendiri; admin semuanya. Trigger server-side menulis
// notifikasi untuk semua admin di setiap insert — aplikasi TIDAK
// menulis notifikasi sendiri.

import '../../core/result.dart';
import '../../core/supabase_client.dart';

typedef EmergencyAlert = Map<String, dynamic>;

class EmergencyAlertRepository {
  EmergencyAlertRepository();

  /// Kirim peringatan darurat. [bookingId] = pesanan aktif mitra
  /// saat itu (boleh null). [lat]/[lng] boleh null bila lokasi
  /// tidak bisa didapat — peringatan tetap dikirim. Mengembalikan
  /// id peringatan baru.
  Future<Result<String>> sendAlert({
    required String partnerId,
    String? bookingId,
    double? lat,
    double? lng,
  }) async {
    try {
      final rows = await SewaanSupabase.client
          .from('partner_emergency_alerts')
          .insert({
            'partner_id': partnerId,
            'booking_id': bookingId,
            'lat': lat,
            'lng': lng,
          })
          .select('id')
          .single();
      return Ok((rows as Map<String, dynamic>)['id'] as String);
    } catch (e) {
      return Result.fail('Peringatan darurat gagal dikirim: $e');
    }
  }

  /// Peringatan AKTIF terbaru milik mitra ini (null bila tidak ada).
  /// Dipakai Beranda Mitra untuk banner + cegah duplikat tak sengaja.
  Future<Result<EmergencyAlert?>> myActiveAlert(String partnerId) async {
    try {
      final row = await SewaanSupabase.client
          .from('partner_emergency_alerts')
          .select()
          .eq('partner_id', partnerId)
          .eq('status', 'active')
          .order('created_at', ascending: false)
          .limit(1)
          .maybeSingle();
      return Ok(row as EmergencyAlert?);
    } catch (e) {
      return Result.fail('Tidak bisa memeriksa peringatan aktif: $e');
    }
  }

  /// Tandai peringatan selesai (admin, atau mitra sendiri untuk
  /// membatalkan). [note] opsional — catatan admin/mitra.
  Future<Result<void>> resolveAlert({
    required String alertId,
    String? note,
  }) async {
    try {
      final uid = SewaanSupabase.client.auth.currentUser?.id;
      await SewaanSupabase.client
          .from('partner_emergency_alerts')
          .update({
            'status': 'resolved',
            'resolved_at': DateTime.now().toUtc().toIso8601String(),
            'resolved_by': uid,
            'resolution_note': (note == null || note.trim().isEmpty)
                ? null
                : note.trim(),
          })
          .eq('id', alertId);
      return const Ok(null);
    } catch (e) {
      return Result.fail('Peringatan gagal ditandai selesai: $e');
    }
  }

  /// Daftar peringatan untuk admin (aktif dulu, terbaru dulu).
  /// Menyertakan nama mitra + kode pesanan bila ada.
  Future<Result<List<EmergencyAlert>>> listAlerts({int limit = 100}) async {
    try {
      final rows = await SewaanSupabase.client
          .from('partner_emergency_alerts')
          .select('*, partner_profiles(display_name), bookings(booking_code)')
          .order('status', ascending: true)
          .order('created_at', ascending: false)
          .limit(limit);
      return Ok(List<EmergencyAlert>.from(rows as List));
    } catch (e) {
      return Result.fail('Tidak bisa memuat peringatan darurat: $e');
    }
  }

  /// Jumlah peringatan AKTIF — badge di Dashboard Admin.
  Future<int> countActiveAlerts() async {
    try {
      final rows = await SewaanSupabase.client
          .from('partner_emergency_alerts')
          .select('id')
          .eq('status', 'active')
          .limit(99);
      return (rows as List).length;
    } catch (_) {
      return 0;
    }
  }

  /// Lokasi live terbaru mitra untuk satu pesanan (tabel 0010,
  /// ditulis aplikasi mitra selama pesanan berjalan). Best-effort:
  /// gagal -> null (halaman admin tetap menampilkan snapshot
  /// peringatan).
  Future<Result<EmergencyAlert?>> latestLiveLocation(
    String bookingId,
  ) async {
    try {
      final row = await SewaanSupabase.client
          .from('partner_live_locations')
          .select('lat, lng, recorded_at')
          .eq('booking_id', bookingId)
          .order('recorded_at', ascending: false)
          .limit(1)
          .maybeSingle();
      return Ok(row as EmergencyAlert?);
    } catch (e) {
      return Result.fail('Tidak bisa memuat lokasi live: $e');
    }
  }
}
