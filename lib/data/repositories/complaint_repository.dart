// SEWAAN - Complaints (pengaduan) repository.
//
// Consumer reporting flow (Q1-Q6): only the customer who owns the booking
// may file a complaint about it. A complaint record can hold the written
// decision / resolution, who resolved it and when (resolution,
// resolved_by, resolved_at, status) and the audit trail is the row itself
// plus created_at / updated_at. The admin decision and the (max 1) appeal
// to a different admin are OUT of scope here - this is the consumer
// reporting side only.
//
// Emergency reports are complaints too: they are filed with category
// 'lainnya' and the description prefixed "[DARURAT] ", so the admin queue
// can put them first. The complaints table has no priority column
// (migrations 0001-0008 are frozen), so no column was added; the prefix
// is the priority marker, and it is also shown to the customer.
// The emergency CALL itself is a SIMULATION (no call centre exists yet,
// no number, no real call) - see EmergencyPage.

import '../../core/errors.dart';
import '../../core/result.dart';
import '../../core/supabase_client.dart';

/// Complaint categories (complaints.category, migration 0001).
const List<String> complaintCategories = [
  'tidak datang',
  'hasil buruk',
  'pembayaran',
  'perilaku',
  'lainnya',
];

const String emergencyPrefix = '[DARURAT] ';

class ComplaintRepository {
  /// Files a complaint about [bookingId] for the signed-in customer.
  /// Enforces Q1 in the app: the booking must belong to the caller.
  /// Returns Ok(complaint id) or Fail(reason).
  Future<Result<String>> fileComplaint({
    required String bookingId,
    required String category,
    required String description,
    bool emergency = false,
  }) async {
    try {
      final client = SewaanSupabase.client;
      final uid = client.auth.currentUser?.id;
      if (uid == null) return const Fail('Anda harus masuk dulu.');
      // complaints.filed_by merujuk users: pastikan baris profil ada dulu.
      if (!await SewaanSupabase.ensureUserProfile()) {
        return const Fail(
          'Profil akun Anda belum lengkap. Silakan keluar lalu masuk lagi, '
          'kemudian coba kirim pengaduan lagi.',
        );
      }
      if (description.trim().isEmpty) {
        return const Fail('Tulis dulu masalahnya.');
      }
      final booking = await client
          .from('bookings')
          .select('id, customer_id, partner_id')
          .eq('id', bookingId)
          .maybeSingle();
      if (booking == null) return const Fail('Pesanan tidak ditemukan.');
      if (booking['customer_id'] != uid) {
        return const Fail(
          'Hanya pelanggan pemilik pesanan yang boleh mengadu.',
        );
      }
      final partnerId = booking['partner_id'] as String?;
      String? againstUserId;
      if (partnerId != null) {
        final partner = await client
            .from('partner_profiles')
            .select('user_id')
            .eq('id', partnerId)
            .maybeSingle();
        againstUserId = partner?['user_id'] as String?;
      }
      final text = emergency
          ? '$emergencyPrefix${description.trim()}'
          : description.trim();
      final row = await client
          .from('complaints')
          .insert({
            'booking_id': bookingId,
            'filed_by': uid,
            'against_user_id': againstUserId,
            'category': emergency ? 'lainnya' : category,
            'description': text,
            'status': 'open',
          })
          .select('id')
          .single();
      return Ok(row['id'] as String);
    } catch (e) {
      return Fail(SewaanErrorMessages.from(e));
    }
  }

  /// My bookings, for the complaint form's booking picker.
  Future<Result<List<Map<String, dynamic>>>> myBookings() async {
    try {
      final client = SewaanSupabase.client;
      final uid = client.auth.currentUser?.id;
      if (uid == null) return const Fail('Anda harus masuk dulu.');
      final rows = await client
          .from('bookings')
          .select('id, booking_code, status, scheduled_at, total_price')
          .eq('customer_id', uid)
          .order('created_at', ascending: false)
          .limit(50);
      return Ok(List<Map<String, dynamic>>.from(rows as List));
    } catch (e) {
      return Fail('Tidak bisa memuat pesanan: $e');
    }
  }

  /// My complaints, newest first, DARURAT first (admin queue order).
  Future<Result<List<Map<String, dynamic>>>> myComplaints() async {
    try {
      final client = SewaanSupabase.client;
      final uid = client.auth.currentUser?.id;
      if (uid == null) return const Fail('Anda harus masuk dulu.');
      final rows = await client
          .from('complaints')
          .select(
            'id, booking_id, category, description, status, '
            'resolution, resolved_by, resolved_at, created_at',
          )
          .eq('filed_by', uid)
          .order('created_at', ascending: false)
          .limit(50);
      final list = List<Map<String, dynamic>>.from(rows as List);
      list.sort((a, b) {
        final ea = (a['description'] as String? ?? '').startsWith(
          emergencyPrefix,
        );
        final eb = (b['description'] as String? ?? '').startsWith(
          emergencyPrefix,
        );
        if (ea != eb) return ea ? -1 : 1;
        return 0;
      });
      return Ok(list);
    } catch (e) {
      return Fail('Tidak bisa memuat pengaduan: $e');
    }
  }
}
