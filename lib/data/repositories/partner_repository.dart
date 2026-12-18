// SEWAAN MITRA - Partner repository.
//
// All partner-side reads/writes against the SAME Supabase backend as the
// consumer app: partner_profiles, partner_services, bookings, payments,
// commissions, partner_documents, booking_status_history.
// Status changes NEVER update bookings directly: they go through the
// transition_booking() RPC (migration 0003), which also writes the
// history row. Every query degrades to an honest empty state when the
// cloud tables are still empty / not yet pushed.

import '../../core/errors.dart';
import '../../core/result.dart';
import '../../core/supabase_client.dart';
import '../models/booking.dart';

class PartnerRepository {
  String? get _uid => SewaanSupabase.client.auth.currentUser?.id;

  Future<Result<Map<String, dynamic>?>> myProfile() async {
    try {
      final uid = _uid;
      if (uid == null) return const Fail('Anda harus masuk dulu.');
      final row = await SewaanSupabase.client
          .from('partner_profiles')
          .select()
          .eq('user_id', uid)
          .maybeSingle();
      return Ok(row);
    } catch (e) {
      return Fail(SewaanErrorMessages.from(e));
    }
  }

  Future<Result<String>> createProfile({
    required String displayName,
    String? bio,
    double? baseLat,
    double? baseLng,
  }) async {
    try {
      final uid = _uid;
      if (uid == null) return const Fail('Anda harus masuk dulu.');
      // partner_profiles.user_id merujuk users: pastikan baris profil ada dulu.
      if (!await SewaanSupabase.ensureUserProfile()) {
        return const Fail(
          'Profil akun Anda belum lengkap. Silakan keluar lalu masuk lagi, '
          'kemudian coba daftar sebagai mitra lagi.',
        );
      }
      final row = await SewaanSupabase.client
          .from('partner_profiles')
          .insert({
            'user_id': uid,
            'display_name': displayName.trim(),
            'bio': (bio ?? '').trim().isEmpty ? null : bio!.trim(),
            'base_lat': baseLat,
            'base_lng': baseLng,
            'verification_status': 'pending',
            'is_online': false,
          })
          .select('id')
          .single();
      return Ok(row['id'] as String);
    } catch (e) {
      return Fail(SewaanErrorMessages.from(e));
    }
  }

  Future<Result<void>> updateProfile(
    String partnerId,
    Map<String, dynamic> patch,
  ) async {
    try {
      await SewaanSupabase.client
          .from('partner_profiles')
          .update(patch)
          .eq('id', partnerId);
      return const Ok(null);
    } catch (e) {
      return Fail(SewaanErrorMessages.from(e));
    }
  }

  Future<Result<List<Map<String, dynamic>>>> myServices(
    String partnerId,
  ) async {
    try {
      final rows = await SewaanSupabase.client
          .from('partner_services')
          .select(
            'id, service_id, price, description, is_available, '
            'services(id, name, slug, unit)',
          )
          .eq('partner_id', partnerId)
          .order('created_at', ascending: true);
      return Ok(List<Map<String, dynamic>>.from(rows as List));
    } catch (e) {
      return Fail(SewaanErrorMessages.from(e));
    }
  }

  Future<Result<String>> addService({
    required String partnerId,
    required String serviceId,
    required int price,
    String? description,
  }) async {
    try {
      final row = await SewaanSupabase.client
          .from('partner_services')
          .insert({
            'partner_id': partnerId,
            'service_id': serviceId,
            'price': price,
            'description': description,
            'is_available': true,
          })
          .select('id')
          .single();
      return Ok(row['id'] as String);
    } catch (e) {
      return Fail(SewaanErrorMessages.from(e));
    }
  }

  Future<Result<void>> updateService(
    String id,
    Map<String, dynamic> patch,
  ) async {
    try {
      await SewaanSupabase.client
          .from('partner_services')
          .update(patch)
          .eq('id', id);
      return const Ok(null);
    } catch (e) {
      return Fail(SewaanErrorMessages.from(e));
    }
  }

  /// Hapus layanan mitra. Bila sudah ada pesanan (foreign key),
  /// layanan diarsipkan (soft delete): hilang dari daftar aktif,
  /// riwayat pesanan tetap aman. Pesan selalu Bahasa Indonesia.
  Future<Result<String>> removeService(String id) async {
    try {
      await SewaanSupabase.client
          .from('partner_services')
          .delete()
          .eq('id', id);
      return const Ok('Layanan dihapus.');
    } catch (e) {
      final text = e.toString();
      if (text.contains('23503') || text.contains('foreign key')) {
        try {
          await SewaanSupabase.client
              .from('partner_services')
              .update({
                'is_available': false,
                'archived_at': DateTime.now().toUtc().toIso8601String(),
              })
              .eq('id', id);
          return const Ok(
            'Layanan sudah punya riwayat pesanan, jadi diarsipkan '
            'dan tidak tampil lagi. Riwayat pesanan tetap aman.',
          );
        } catch (e2) {
          return Fail(SewaanErrorMessages.from(e2));
        }
      }
      return Fail(SewaanErrorMessages.from(e));
    }
  }

  /// Nama pelanggan untuk pesanan mitra ini.
  ///
  /// RPC `booked_customer_names` (migrasi 0040): nama ada di
  /// users.full_name; RPC hanya mengembalikan pelanggan yang
  /// memesan ke mitra pemanggil. (Query lama ke
  /// customer_profiles.full_name selalu gagal — kolom itu tidak
  /// ada — itulah sebab nama tampil generik "Pelanggan".)
  Future<Result<Map<String, String>>> bookedCustomerNames(
    List<String> customerIds,
  ) async {
    if (customerIds.isEmpty) return Result.ok(<String, String>{});
    try {
      final rows = await SewaanSupabase.client.rpc(
        'booked_customer_names',
        params: {'p_customer_ids': customerIds},
      );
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
      return Result.fail('Nama pelanggan tidak bisa dimuat: $e');
    }
  }

  /// Jumlah pesanan SELESAI pelanggan di seluruh SEWAAN (Phase 32,
  /// Info Pelanggan untuk Mitra — kuncian 9 Des 08:35 WIB).
  ///
  /// Memakai RPC `customer_completed_orders_count` (migrasi 0029),
  /// BUKAN hitungan langsung dari klien: RLS bookings_select hanya
  /// mengizinkan mitra melihat pesanannya sendiri, jadi hitungan
  /// langsung akan salah menampilkan pelanggan mapan sebagai
  /// "Pelanggan baru" bila pesanannya selesai dengan mitra lain.
  /// RPC mengembalikan SATU angka saja dan menolak pemanggil yang
  /// tidak berhak (bukan mitra pelanggan itu / bukan pelanggan itu
  /// sendiri / bukan admin) — bukan 0, supaya tidak salah tampil
  /// sebagai pelanggan baru.
  /// Sebelum migrasi 0029 di-push, RPC belum ada -> Fail, dan kartu
  /// menampilkan "belum bisa dimuat" (bukan angka palsu).
  Future<Result<int>> customerCompletedOrdersCount(String customerId) async {
    try {
      final count = await SewaanSupabase.client.rpc(
        'customer_completed_orders_count',
        params: {'p_customer_id': customerId},
      );
      return Result.ok((count as num).toInt());
    } catch (e) {
      return Result.fail('Info pelanggan belum bisa dimuat: $e');
    }
  }

  Future<Result<List<Map<String, dynamic>>>> myBookings(
    String partnerId,
  ) async {
    try {
      final rows = await SewaanSupabase.client
          .from('bookings')
          .select(
            'id, booking_code, customer_id, partner_id, partner_service_id, status, scheduled_at, '
            'total_price, partner_amount, commission_amount, '
            'payment_method, created_at, completed_at, quantity',
          )
          .eq('partner_id', partnerId)
          .order('created_at', ascending: false)
          .limit(100);
      return Ok(List<Map<String, dynamic>>.from(rows as List));
    } catch (e) {
      return Fail(SewaanErrorMessages.from(e));
    }
  }

  /// Satu pesanan milik mitra ini, untuk halaman detail mitra.
  ///
  /// Filter ganda id + partner_id: RLS SELECT yang sama dengan
  /// [myBookings] mengizinkannya, dan pesanan mitra lain tidak bisa
  /// bocor lewat rute ini. Memakai `.select()` penuh supaya
  /// [Booking.fromJson] mendapat semua kolom non-null.
  Future<Result<Booking>> getBookingById(
    String bookingId,
    String partnerId,
  ) async {
    try {
      final row = await SewaanSupabase.client
          .from('bookings')
          .select()
          .eq('id', bookingId)
          .eq('partner_id', partnerId)
          .maybeSingle();
      if (row == null) return const Fail('Pesanan tidak ditemukan.');
      return Ok(Booking.fromJson(row));
    } catch (e) {
      return Fail(SewaanErrorMessages.from(e));
    }
  }

  /// Klaim pembayaran per pesanan (Phase 17, gate Terima non-tunai).
  ///
  /// Mengembalikan peta bookingId -> waktu klaim pelanggan
  /// (payments.transfer_claimed_at). Entri ada bila baris payments
  /// ditemukan; nilai null berarti ada baris tapi belum diklaim.
  /// Bila beberapa baris pembayaran ada untuk satu pesanan, klaim
  /// mana pun membuka gate (yang sudah diklaim yang dipakai).
  /// (RLS payments_select, migrasi 0002) — pola yang sama dengan
  /// [myPayments].
  Future<Result<Map<String, DateTime?>>> paymentClaims(
    List<String> bookingIds,
  ) async {
    try {
      if (bookingIds.isEmpty) return const Ok({});
      final rows = await SewaanSupabase.client
          .from('payments')
          .select('booking_id, transfer_claimed_at')
          .inFilter('booking_id', bookingIds);
      final claims = <String, DateTime?>{};
      for (final row in rows as List) {
        final id = row['booking_id'] as String;
        final raw = row['transfer_claimed_at'] as String?;
        final claimed = raw == null ? null : DateTime.tryParse(raw);
        final existing = claims[id];
        if (!claims.containsKey(id) || (existing == null && claimed != null)) {
          claims[id] = claimed;
        }
      }
      return Ok(claims);
    } catch (e) {
      return Fail(SewaanErrorMessages.from(e));
    }
  }

  /// Moves a booking through the state machine (RPC, migration 0003).
  Future<Result<void>> transitionBooking({
    required String bookingId,
    required String toStatus,
    String? note,
  }) async {
    try {
      final uid = _uid;
      if (uid == null) return const Fail('Anda harus masuk dulu.');
      await SewaanSupabase.client.rpc(
        'transition_booking',
        params: {
          'p_booking_id': bookingId,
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

  Future<Result<List<Map<String, dynamic>>>> statusHistory(
    String bookingId,
  ) async {
    try {
      final rows = await SewaanSupabase.client
          .from('booking_status_history')
          .select('id, from_status, to_status, changed_by, note, created_at')
          .eq('booking_id', bookingId)
          .order('created_at', ascending: true);
      return Ok(List<Map<String, dynamic>>.from(rows as List));
    } catch (e) {
      return Fail(SewaanErrorMessages.from(e));
    }
  }

  /// Catatan (note) TERAKHIR per pesanan (Phase 28): alasan
  /// pembatalan/penolakan terlihat di DAFTAR pesanan, bukan hanya
  /// di detail. Satu query untuk banyak pesanan; hanya baris dengan
  /// note yang diisi yang dikembalikan (yang terbaru menang karena
  /// urutan created_at menurun).
  Future<Result<Map<String, String>>> latestStatusNotes(
    List<String> bookingIds,
  ) async {
    if (bookingIds.isEmpty) return const Ok({});
    try {
      final rows = await SewaanSupabase.client
          .from('booking_status_history')
          .select('booking_id, note, created_at')
          .inFilter('booking_id', bookingIds)
          .order('created_at', ascending: false);
      final notes = <String, String>{};
      for (final row in (rows as List).cast<Map<String, dynamic>>()) {
        final id = row['booking_id'] as String?;
        final note = (row['note'] as String?)?.trim();
        if (id == null || note == null || note.isEmpty) continue;
        notes.putIfAbsent(id, () => note);
      }
      return Ok(notes);
    } catch (e) {
      return Fail(SewaanErrorMessages.from(e));
    }
  }

  Future<Result<List<Map<String, dynamic>>>> myPayments(
    String partnerId,
  ) async {
    try {
      final bookings = await SewaanSupabase.client
          .from('bookings')
          .select('id')
          .eq('partner_id', partnerId)
          .limit(200);
      final ids = (bookings as List).map((b) => b['id'] as String).toList();
      if (ids.isEmpty) return const Ok([]);
      final rows = await SewaanSupabase.client
          .from('payments')
          .select(
            'id, booking_id, method, status, amount, paid_at, '
            'created_at',
          )
          .inFilter('booking_id', ids)
          .order('created_at', ascending: false)
          .limit(100);
      return Ok(List<Map<String, dynamic>>.from(rows as List));
    } catch (e) {
      return Fail(SewaanErrorMessages.from(e));
    }
  }

  Future<Result<List<Map<String, dynamic>>>> myCommissions(
    String partnerId,
  ) async {
    try {
      final rows = await SewaanSupabase.client
          .from('commissions')
          .select(
            'id, booking_id, commission_amount, rate_percent, '
            'payout_status, created_at',
          )
          .eq('partner_id', partnerId)
          .order('created_at', ascending: false)
          .limit(100);
      return Ok(List<Map<String, dynamic>>.from(rows as List));
    } catch (e) {
      return Fail(SewaanErrorMessages.from(e));
    }
  }

  Future<Result<List<Map<String, dynamic>>>> myDocuments(
    String partnerId,
  ) async {
    try {
      final rows = await SewaanSupabase.client
          .from('partner_documents')
          .select(
            'id, doc_type, storage_path, status, review_note, '
            'created_at',
          )
          .eq('partner_id', partnerId)
          .order('created_at', ascending: false);
      return Ok(List<Map<String, dynamic>>.from(rows as List));
    } catch (e) {
      return Fail(SewaanErrorMessages.from(e));
    }
  }
}
