// SEWAAN — Repository: booking.
// Perubahan status HANYA lewat Edge Function transition-booking
// (memanggil transition_booking() di server). Repository ini TIDAK
// PERNAH update kolom status secara langsung.
import 'dart:io';

import 'package:image_picker/image_picker.dart';

import '../../core/booking_address.dart';
import '../../core/errors.dart';
import '../../core/result.dart';
import '../../core/supabase_client.dart';
import '../../features/booking/house_photo.dart';
import '../models/booking.dart';
import 'payment_repository.dart';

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
        (rows as List)
            .map((e) => Booking.fromJson(e as Map<String, dynamic>))
            .toList(),
      );
    } catch (e) {
      return Result.fail(SewaanErrorMessages.from(e));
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
      return Result.ok(
        Booking.fromJson(data['booking'] as Map<String, dynamic>),
      );
    } catch (e) {
      return Result.fail(SewaanErrorMessages.from(e));
    }
  }

  /// Membuat pesanan beserta baris pembayaran pertamanya.
  ///
  /// Harga dibaca ulang dari server (partner_services.price serta
  /// platform_settings commission_rate_percent / service_fee_default)
  /// — pemanggil tidak pernah memasok nominal. Total mengikuti
  /// check di migrasi 0001: total = service_price + service_fee,
  /// partner = total - commission, dengan commission = service_fee
  /// + round(service_price * rate / 100) sesuai guard server
  /// (migrasi 0076: biaya layanan pelanggan Rp1.000, gratis 3
  /// pesanan pertama, upah mitra utuh pada rate 0). Check di
  /// database adalah verifikasi akhir atas hitungan ini.
  ///
  /// Live, metode ini butuh tabel bookings / payments /
  /// partner_services / platform_settings dari migrasi 0001+0003, yang
  /// belum ada di Supabase Cloud (db push menunggu persetujuan
  /// pemilik). Sampai migrasi itu di-push, insert gagal dengan pesan
  /// "database belum siap". Status pesanan TIDAK pernah diubah
  /// langsung di sini — hanya lewat transition-booking (lihat di atas).
  /// CATATAN: booking + pembayaran belum satu transaksi server.
  /// Bila baris pembayaran gagal, pesanan tetap ada dan pesan ke
  /// pelanggan menyatakannya jujur (jangan buat pesanan baru).
  /// RPC transaksi penuh di luar cakupan build 68.
  /// One booking of the signed-in customer, by id.
  Future<Result<Booking>> getBookingById(String bookingId) async {
    try {
      final userId = SewaanSupabase.userId;
      if (userId == null) return const Fail('Silakan login dulu.');
      final row = await SewaanSupabase.client
          .from('bookings')
          .select()
          .eq('id', bookingId)
          .eq('customer_id', userId)
          .maybeSingle();
      if (row == null) return const Fail('Pesanan tidak ditemukan.');
      return Ok(Booking.fromJson(row));
    } on Exception catch (e) {
      return Fail('Tidak bisa memuat pesanan: $e');
    }
  }

  Future<Result<Booking>> createBooking({
    required String partnerServiceId,
    required String address,
    required DateTime scheduledAt,
    String? notes,
    String? landmark,
    String? addressId,
    double? latitude,
    double? longitude,
    String? housePhotoUrl,
    String paymentMethod = 'cash',
    int quantity = 1,
  }) async {
    // Phase 36 (temuan uji live 11 Des 2026): pesanan TANPA lokasi
    // apa pun tidak boleh dibuat — pertahanan lapis bawah di bawah
    // validator form. Penjaga ini jalan SEBELUM menyentuh Supabase
    // (jadi bisa diuji tanpa backend, dan klien lama yang form-nya
    // belum memvalidasi tetap ditahan di sini + di database
    // lewat CHECK migrasi 0032).
    if (!hasLocationSignal(
      addressSnapshot: address,
      addressId: addressId,
      latitude: latitude,
      longitude: longitude,
    )) {
      return const Fail(missingAddressMessage);
    }
    try {
      final userId = SewaanSupabase.userId;
      if (userId == null) {
        return Result.fail('Anda harus masuk terlebih dahulu.');
      }
      // bookings.customer_id merujuk users: pastikan baris profil ada dulu.
      if (!await SewaanSupabase.ensureUserProfile()) {
        return Result.fail(
          'Profil akun Anda belum lengkap. Silakan keluar lalu masuk lagi, '
          'kemudian coba buat pesanan lagi.',
        );
      }
      // Hanya metode yang benar-benar dibuatkan baris pembayaran:
      // tunai, transfer manual, QRIS statis (keputusan terkunci).
      // VA/e-wallet/unknown ditolak EKSPLISIT di sini — dulu lolos
      // tanpa baris pembayaran dan meninggalkan pesanan yatim.
      const supportedMethods = ['cash', 'bank_transfer', 'qris'];
      if (!supportedMethods.contains(paymentMethod)) {
        return Result.fail(
          'Metode pembayaran ini belum tersedia. Pilih tunai, '
          'transfer, atau QRIS.',
        );
      }

      // 1. Harga + mitra dari server (bukan dari pemanggil).
      final serviceRow = await SewaanSupabase.client
          .from('partner_services')
          .select('partner_id, price, is_available')
          .eq('id', partnerServiceId)
          .maybeSingle();
      if (serviceRow == null) {
        return Result.fail('Layanan mitra tidak ditemukan.');
      }
      if (serviceRow['is_available'] != true) {
        return Result.fail('Layanan mitra sedang tidak tersedia.');
      }
      final unitPrice = (serviceRow['price'] as num).toInt();
      final qty = quantity < 1 ? 1 : quantity;
      final servicePrice = unitPrice * qty;
      final partnerId = serviceRow['partner_id'] as String;

      // 2. Komisi + biaya layanan dari platform_settings.
      final settingsRows = await SewaanSupabase.client
          .from('platform_settings')
          .select('key, value')
          .inFilter('key', const [
            'commission_rate_percent',
            'service_fee_default',
          ]);
      int setting(String key, int fallback) {
        for (final row in settingsRows as List) {
          if (row is Map && row['key'] == key) {
            return int.tryParse('${row['value']}') ?? fallback;
          }
        }
        return fallback;
      }

      final commissionRate = setting('commission_rate_percent', 0);
      // Biaya layanan pelanggan (keputusan Riki 19 Des 2026, migrasi
      // 0076): Rp1.000 per pesanan, gratis 3 pesanan pertama.
      // Hitungan yang sama persis dengan guard server: pesanan
      // bukan-uji berstatus aktif/selesai; batal/ditolak tidak
      // menghabiskan jatah. Pesanan ke layanan sendiri (uji) gratis.
      var serviceFee = setting('service_fee_default', 1000);
      final partnerUserRow = await SewaanSupabase.client
          .from('partner_profiles')
          .select('user_id')
          .eq('id', partnerId)
          .maybeSingle();
      if (partnerUserRow?['user_id'] == userId) {
        serviceFee = 0;
      } else {
        final prior = await SewaanSupabase.client
            .from('bookings')
            .select('id')
            .eq('customer_id', userId)
            .eq('is_test', false)
            .inFilter('status', const [
              'pending',
              'accepted',
              'on_the_way',
              'in_progress',
              'completed',
              'disputed',
            ]);
        if ((prior as List).length < 3) serviceFee = 0;
      }
      final totalPrice = servicePrice + serviceFee;
      // Rumus server (guard_bookings_price_insert, 0076): bagian
      // SEWAAN = biaya layanan pelanggan + komisi persen dari harga
      // layanan. Upah mitra utuh pada rate 0:
      // partner_amount = harga layanan.
      final commissionAmount =
          serviceFee + (servicePrice * commissionRate / 100).round();
      final partnerAmount = totalPrice - commissionAmount;

      // 3. INSERT booking (status awal 'pending'; kode diisi trigger).
      final bookingRow = await SewaanSupabase.client
          .from('bookings')
          .insert({
            'customer_id': userId,
            'partner_id': partnerId,
            'partner_service_id': partnerServiceId,
            'address_snapshot': address,
            'scheduled_at': scheduledAt.toIso8601String(),
            'status': 'pending',
            'service_price': servicePrice,
            'quantity': qty,
            'service_fee': serviceFee,
            'total_price': totalPrice,
            'commission_amount': commissionAmount,
            'partner_amount': partnerAmount,
            'payment_method': paymentMethod,
            if (notes != null && notes.isNotEmpty) 'notes': notes,
            if (landmark != null && landmark.trim().isNotEmpty)
              'landmark': landmark.trim(),
            if (addressId != null && addressId.isNotEmpty)
              'address_id': addressId,
            // Pin lokasi checkout (migrasi 0021): hanya bila pelanggan
            // menandai titik di peta. Tanpa kolom ini di cloud, insert
            // menolak — jalankan push migrasi 0021 dulu (lihat laporan).
            if (latitude != null) 'latitude': latitude,
            if (longitude != null) 'longitude': longitude,
            // Foto depan rumah (migrasi 0025): hanya bila pelanggan
            // melampirkan foto. Tanpa kolom ini di cloud, insert
            // menolak — jalankan push migrasi 0025 dulu (lihat laporan).
            if (housePhotoUrl != null && housePhotoUrl.isNotEmpty)
              'house_photo_url': housePhotoUrl,
          })
          .select()
          .single();
      final booking = Booking.fromJson(bookingRow);

      // 4. Baris pembayaran pertama (status 'unpaid'). Tunai, transfer
      // manual, dan QRIS dibuat dengan insert langsung; VA / e-wallet
      // memakai create-payment Edge Function (lihat
      // PaymentRepository.createSimulatedPayment).
      if (paymentMethod == 'cash') {
        final payment = await PaymentRepository().createCashPayment(
          bookingId: booking.id,
          amount: totalPrice,
        );
        if (payment.isFail) {
          return Result.fail(
            'Pesanan ${booking.bookingCode} sudah dibuat, tetapi '
            'catatan pembayaran tunai gagal dibuat. Jangan '
            'buat pesanan baru — buka pesanan ini di Pesanan Saya '
            'dan hubungi bantuan bila pembayaran tidak muncul. '
            '(${payment.message})',
          );
        }
      } else if (paymentMethod == 'bank_transfer') {
        final payment = await PaymentRepository().createManualPayment(
          bookingId: booking.id,
          amount: totalPrice,
        );
        if (payment.isFail) {
          return Result.fail(
            'Pesanan ${booking.bookingCode} sudah dibuat, tetapi '
            'catatan pembayaran transfer gagal dibuat. Jangan '
            'buat pesanan baru — buka pesanan ini di Pesanan Saya '
            'dan hubungi bantuan bila pembayaran tidak muncul. '
            '(${payment.message})',
          );
        }
      } else if (paymentMethod == 'qris') {
        final payment = await PaymentRepository().createQrisPayment(
          bookingId: booking.id,
          amount: totalPrice,
        );
        if (payment.isFail) {
          return Result.fail(
            'Pesanan ${booking.bookingCode} sudah dibuat, tetapi '
            'catatan pembayaran QRIS gagal dibuat. Jangan '
            'buat pesanan baru — buka pesanan ini di Pesanan Saya '
            'dan hubungi bantuan bila pembayaran tidak muncul. '
            '(${payment.message})',
          );
        }
      }
      return Result.ok(booking);
    } catch (e) {
      return Result.fail(SewaanErrorMessages.from(e));
    }
  }

  /// Unggah foto depan rumah ke bucket booking_house_photos (migrasi
  /// 0025), di folder pengguna sendiri (`<uid>/...`). Mengembalikan
  /// URL publik. Dipakai checkout SEBELUM createBooking, supaya URL
  /// bisa langsung tersimpan bersama pesanan. Pola yang sama dengan
  /// KontrakanRepository.uploadPhoto.
  Future<Result<String>> uploadHousePhoto(XFile picked) async {
    try {
      final userId = SewaanSupabase.userId;
      if (userId == null) return const Fail('Anda harus masuk dulu.');
      final file = File(picked.path);
      final path = housePhotoPath(
        userId: userId,
        timestampMs: DateTime.now().millisecondsSinceEpoch,
        ext: safeHousePhotoExtension(picked.path),
      );
      await SewaanSupabase.client.storage
          .from(housePhotoBucket)
          .upload(path, file);
      final url = SewaanSupabase.client.storage
          .from(housePhotoBucket)
          .getPublicUrl(path);
      return Ok(url);
    } catch (e) {
      return Fail('Foto gagal diunggah: $e');
    }
  }
}
