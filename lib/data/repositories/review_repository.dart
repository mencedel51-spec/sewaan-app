// SEWAAN - Rating & ulasan repository (reviews, migration 0001).
//
// One review per booking (reviews.booking_id is UNIQUE). Server-side RLS
// only allows a review when the booking belongs to the caller and its
// status is 'completed', so rating is only possible after the order is
// done. The partner's public rating (partner_profiles.rating_avg /
// rating_count) is maintained by a database trigger; this repository only
// reads it and the review list.

import '../../core/errors.dart';
import '../../core/result.dart';
import '../../core/supabase_client.dart';

class ReviewRepository {
  Future<Result<String>> submitReview({
    required String bookingId,
    required String partnerId,
    required int rating,
    String? comment,
  }) async {
    try {
      final client = SewaanSupabase.client;
      final uid = client.auth.currentUser?.id;
      if (uid == null) return const Fail('Anda harus masuk dulu.');
      // reviews.customer_id merujuk users: pastikan baris profil ada dulu.
      if (!await SewaanSupabase.ensureUserProfile()) {
        return const Fail(
          'Profil akun Anda belum lengkap. Silakan keluar lalu masuk lagi, '
          'kemudian coba kirim ulasan lagi.',
        );
      }
      if (rating < 1 || rating > 5) {
        return const Fail('Bintang harus 1 sampai 5.');
      }
      // Idempotent: bila ulasan untuk pesanan ini sudah ada (mis. tombol
      // ditekan dua kali, atau halaman dibuka ulang setelah penilaian
      // terkirim), anggap sukses dan jangan insert dua kali. Aturan
      // sekali-per-pesanan di server tetap berlaku; di sini kita hanya
      // tidak mengulang insert yang sudah berhasil.
      final existing = await myReviewForBooking(bookingId);
      final existingRow = existing.value;
      if (existingRow != null) {
        return Ok(existingRow['id'] as String);
      }
      final row = await client
          .from('reviews')
          .insert({
            'booking_id': bookingId,
            'customer_id': uid,
            'partner_id': partnerId,
            'rating': rating,
            'comment': (comment ?? '').trim().isEmpty ? null : comment!.trim(),
          })
          .select('id')
          .single();
      return Ok(row['id'] as String);
    } catch (e) {
      // Pelanggaran unique (23505 / duplicate key): insert sudah pernah
      // berhasil, jadi anggap sukses, bukan error. Baca ulang baris
      // ulasan yang sudah ada dan kembalikan id-nya.
      final text = e.toString();
      if (text.contains('23505') ||
          text.contains('duplicate key') ||
          text.contains('reviews_booking_id_key')) {
        final retry = await myReviewForBooking(bookingId);
        final row = retry.value;
        if (row != null) {
          return Ok(row['id'] as String);
        }
        return const Fail(
          'Penilaian untuk pesanan ini sudah terkirim. Tidak perlu mengirim ulang.',
        );
      }
      return Fail(SewaanErrorMessages.from(e));
    }
  }

  Future<Result<Map<String, dynamic>?>> myReviewForBooking(
    String bookingId,
  ) async {
    try {
      final client = SewaanSupabase.client;
      final row = await client
          .from('reviews')
          .select('id, rating, comment, created_at')
          .eq('booking_id', bookingId)
          .maybeSingle();
      return Ok(row);
    } catch (e) {
      return Fail('Tidak bisa memuat ulasan: $e');
    }
  }

  Future<Result<List<Map<String, dynamic>>>> reviewsForPartner(
    String partnerId,
  ) async {
    try {
      final client = SewaanSupabase.client;
      final rows = await client
          .from('reviews')
          .select('id, rating, comment, customer_id, created_at')
          .eq('partner_id', partnerId)
          .filter('deleted_at', 'is', null)
          .order('created_at', ascending: false)
          .limit(20);
      return Ok(List<Map<String, dynamic>>.from(rows as List));
    } catch (e) {
      return Fail('Tidak bisa memuat ulasan: $e');
    }
  }
}
