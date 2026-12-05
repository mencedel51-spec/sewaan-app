// SEWAAN — Repository: booking.
// Perubahan status HANYA lewat Edge Function transition-booking
// (memanggil transition_booking() di server). Repository ini TIDAK
// PERNAH update kolom status secara langsung.
import '../../core/result.dart';
import '../../core/supabase_client.dart';
import '../models/booking.dart';

class BookingRepository {
  Future<Result<List<Booking>>> myBookingsAsCustomer() async {
    try {
      final userId = SewaanSupabase.userId;
      if (userId == null) return Result.fail('Anda belum masuk.');
      final rows = await SewaanSupabase.client
          .from('bookings')
          .select()
          .eq('customer_id', userId)
          .isFilter('deleted_at', null)
          .order('created_at', ascending: false);
      return Result.ok(
          (rows as List).map((e) => Booking.fromJson(e as Map<String, dynamic>)).toList());
    } catch (e) {
      return Result.fail(e.toString());
    }
  }

  Future<Result<Booking>> transition({
    required String bookingId,
    required String toStatus,
    String? note,
  }) async {
    try {
      final res = await SewaanSupabase.client.functions.invoke(
        'transition-booking',
        body: {'booking_id': bookingId, 'to_status': toStatus, 'note': note},
      );
      final data = res.data as Map<String, dynamic>;
      if (data['error'] != null) return Result.fail(data['error'].toString());
      return Result.ok(Booking.fromJson(data['booking'] as Map<String, dynamic>));
    } catch (e) {
      return Result.fail(e.toString());
    }
  }

  // TODO Phase 5/8: createBooking() — INSERT bookings + payments tunai/
  // manual, memakai harga dari partner_services (dibaca ulang server).
  // JANGAN hitung total_price di klien tanpa memverifikasi ke server.
}
