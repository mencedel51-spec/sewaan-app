// Phase 36 — Dua temuan uji live Riki (11 Des 2026, MENGHALANGI peluncuran).
//
// Temuan 1: orderan masuk TANPA bunyi/getar/kartu (pesanan 0013).
// Temuan 2: pelanggan bisa memesan TANPA alamat sama sekali
// (0012 snapshot "p", 0013 snapshot "", 0014 snapshot "").
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sewaan/core/booking_address.dart';
import 'package:sewaan/core/partner_order_notifier.dart';
import 'package:sewaan/data/repositories/booking_repository.dart';

void main() {
  group('hasLocationSignal (Phase 36, temuan 2)', () {
    test('snapshot >= 10 karakter = ada sinyal lokasi', () {
      expect(
        hasLocationSignal(addressSnapshot: 'Jl. Melati No. 12, Sewan'),
        isTrue,
      );
      expect(
        hasLocationSignal(addressSnapshot: '1234567890'),
        isTrue,
      );
    });

    test('snapshot 9 karakter = TIDAK ada sinyal (batas 10)', () {
      expect(hasLocationSignal(addressSnapshot: '123456789'), isFalse);
    });

    test('snapshot kosong / "p" = TIDAK ada sinyal (bukti 0012/0013/0014)',
        () {
      expect(hasLocationSignal(addressSnapshot: ''), isFalse);
      expect(hasLocationSignal(addressSnapshot: 'p'), isFalse);
      expect(hasLocationSignal(addressSnapshot: '   '), isFalse);
    });

    test('address_id saja = ada sinyal (mitra bisa buka alamat tersimpan)',
        () {
      expect(
        hasLocationSignal(
          addressSnapshot: '',
          addressId: 'addr-123',
        ),
        isTrue,
      );
      expect(
        hasLocationSignal(addressSnapshot: 'x', addressId: '  '),
        isFalse,
      );
    });

    test('pin lat+lng saja = ada sinyal (mitra bisa navigasi via pin)', () {
      expect(
        hasLocationSignal(
          addressSnapshot: '',
          latitude: -6.12,
          longitude: 106.57,
        ),
        isTrue,
      );
      expect(
        hasLocationSignal(addressSnapshot: '', latitude: -6.12),
        isFalse,
      );
      expect(
        hasLocationSignal(addressSnapshot: '', longitude: 106.57),
        isFalse,
      );
    });
  });

  group('validateCheckoutAddress (Phase 36, temuan 2)', () {
    test('null / kosong / pendek ditolak dengan pesan yang sama', () {
      const expected = 'Tulis alamat lengkap (minimal 10 karakter).';
      expect(validateCheckoutAddress(null), expected);
      expect(validateCheckoutAddress(''), expected);
      expect(validateCheckoutAddress('p'), expected);
      expect(validateCheckoutAddress('123456789'), expected);
    });

    test('10 karakter atau lebih lolos', () {
      expect(validateCheckoutAddress('1234567890'), isNull);
      expect(
        validateCheckoutAddress('  Jl. Melati No. 12  '),
        isNull,
      );
    });
  });

  group('createBooking guard (Phase 36, temuan 2)', () {
    test('tanpa sinyal lokasi -> gagal dengan pesan alamat (tanpa Supabase)',
        () async {
      final result = await BookingRepository().createBooking(
        partnerServiceId: 'svc-1',
        address: '',
        scheduledAt: DateTime.now().add(const Duration(days: 1)),
      );
      expect(result.isFail, isTrue);
      expect(result.message, missingAddressMessage);
    });

    test('snapshot "p" -> gagal dengan pesan alamat', () async {
      final result = await BookingRepository().createBooking(
        partnerServiceId: 'svc-1',
        address: 'p',
        scheduledAt: DateTime.now().add(const Duration(days: 1)),
      );
      expect(result.isFail, isTrue);
      expect(result.message, missingAddressMessage);
    });

    test('snapshot valid -> lolos guard (gagal belakangan di Supabase, '
        'bukan karena alamat)', () async {
      final result = await BookingRepository().createBooking(
        partnerServiceId: 'svc-1',
        address: 'Jl. Melati No. 12, Sewan',
        scheduledAt: DateTime.now().add(const Duration(days: 1)),
      );
      expect(result.isFail, isTrue);
      expect(result.message, isNot(missingAddressMessage));
    });
  });

  group('migrasi 0032 (Phase 36, temuan 2)', () {
    test('CHECK + NOT VALID + tiga cabang sinyal lokasi', () {
      // Baca file migrasi ASLI (bukan string di test) — aturannya
      // harus sama persis dengan hasLocationSignal di atas (diuji di
      // Postgres lokal juga).
      final sql = File(
        'supabase/migrations/0032_bookings_address_required.sql',
      ).readAsStringSync();
      expect(sql, contains('bookings_location_required'));
      expect(sql, contains('NOT VALID'));
      expect(sql, contains('length(btrim(coalesce(address_snapshot'));
      expect(sql, contains('address_id IS NOT NULL'));
      expect(sql, contains('latitude IS NOT NULL AND longitude IS NOT NULL'));
    });
  });

  group('AlertDiagnostics (Phase 36, temuan 1)', () {
    test('keadaan awal: semua kosong', () {
      const diag = AlertDiagnostics();
      expect(diag.initError, isNull);
      expect(diag.notificationsEnabled, isNull);
      expect(diag.lastAlertAt, isNull);
      expect(diag.lastAlertBookingId, isNull);
      expect(diag.lastAlertVibrateOk, isNull);
      expect(diag.lastAlertShowOk, isNull);
      expect(diag.lastAlertError, isNull);
      expect(diag.lastPollAt, isNull);
      expect(diag.lastPollPending, 0);
      expect(diag.lastPollFresh, 0);
      expect(diag.lastAlertSummary, isNull);
    });

    test('copyWith mempertahankan yang tidak diubah', () {
      const diag = AlertDiagnostics();
      final next = diag.copyWith(
        notificationsEnabled: false,
        lastPollPending: 2,
        lastPollFresh: 1,
      );
      expect(next.notificationsEnabled, isFalse);
      expect(next.lastPollPending, 2);
      expect(next.lastPollFresh, 1);
      expect(next.initError, isNull);
    });

    test('lastPollError: dicatat saat polling gagal, dihapus saat sukses',
        () {
      const diag = AlertDiagnostics();
      final failed = diag.copyWith(lastPollError: 'Gagal memuat pesanan.');
      expect(failed.lastPollError, 'Gagal memuat pesanan.');
      final okAgain = failed.copyWith(clearPollError: true);
      expect(okAgain.lastPollError, isNull);
    });

    test('lastPollAlerted: 0 awal; recordPoll membedakan "baru" vs '
        '"dikirim"', () {
      const diag = AlertDiagnostics();
      expect(diag.lastPollAlerted, 0);
      final seen = diag.copyWith(lastPollFresh: 4, lastPollAlerted: 0);
      expect(seen.lastPollFresh, 4);
      expect(seen.lastPollAlerted, 0);
      final sent = seen.copyWith(lastPollAlerted: 4);
      expect(sent.lastPollAlerted, 4);
    });

    test('notificationIdForBooking: SELALU muat di int 32-bit '
        'bertanda (akar masalah 0017)', () {
      // ID pesanan nyata 11 Des 2026 — tiga di antaranya MELUAP di
      // versi lama (0013/0015/0016 > 2^31-1) dan melempar
      // ClassCastException di native cancel()/show().
      const ids = {
        '0013': '82a0532e-54c9-4d9f-bb0a-8727010063d4',
        '0014': '6ab2909b-7858-44be-9af1-301a603ec188',
        '0015': 'e17c4a44-476d-4af3-a7ef-b87d2b1a0f8d',
        '0016': 'a6a56f01-4d1b-4b9b-8c4c-b2d323ebf82d',
        '0017': '3bcf3386-519a-4214-9135-5b6d4d5c2f9b',
      };
      const maxInt32 = 2147483647;
      final seen = <int>{};
      for (final entry in ids.entries) {
        final n = notificationIdForBooking(entry.value);
        expect(n, greaterThan(0), reason: entry.key);
        expect(n, lessThanOrEqualTo(maxInt32), reason: entry.key);
        // Deterministik: cancel harus memakai ID yang sama dengan show.
        expect(notificationIdForBooking(entry.value), n);
        seen.add(n);
      }
      // Kelima pesanan nyata mendapat ID berbeda.
      expect(seen.length, ids.length);
      // ID yang tadinya sudah muat TIDAK BERUBAH (bit atas sudah 0).
      expect(notificationIdForBooking(ids['0014']!), 0x6AB2909B);
      expect(notificationIdForBooking(ids['0017']!), 0x3BCF3386);
    });

    test('lastAlertSummary: jam + getar + tampil', () {
      final diag = AlertDiagnostics(
        lastAlertAt: DateTime(2026, 12, 11, 10, 39, 48),
        lastAlertBookingId: 'booking-1',
        lastAlertVibrateOk: true,
        lastAlertShowOk: false,
      );
      expect(
        diag.lastAlertSummary,
        '10:39:48 • getar OK • tampil GAGAL',
      );
    });
  });

  group('showNewOrder tanpa init (Phase 36, temuan 1)', () {
    test('mencatat diagnostik "belum siap", bukan diam-diam tidak jalan',
        () async {
      final notifier = PartnerOrderNotifier.instance;
      await notifier.showNewOrder(
        bookingId: 'booking-tanpa-init',
        code: 'SWN-TEST',
        totalLabel: 'Rp75.000',
      );
      final diag = notifier.diagnostics.value;
      expect(diag.lastAlertBookingId, 'booking-tanpa-init');
      expect(diag.lastAlertShowOk, isFalse);
      expect(diag.lastAlertVibrateOk, isFalse);
      expect(diag.lastAlertError, contains('belum siap'));
    });
  });

  group('showTestAlert tanpa init (Phase 36, temuan 1)', () {
    test('mencatat diagnostik "belum siap" + id tes, tanpa ubah '
        'lastAlertCycle', () async {
      final notifier = PartnerOrderNotifier.instance;
      final before = notifier.lastAlertCycle.value;
      await notifier.showTestAlert();
      final diag = notifier.diagnostics.value;
      expect(diag.lastAlertBookingId, 'tes-notifikasi');
      expect(diag.lastAlertShowOk, isFalse);
      expect(diag.lastAlertVibrateOk, isFalse);
      expect(diag.lastAlertError, contains('belum siap'));
      // Tes TIDAK boleh mereset hitung mundur layar pesanan masuk.
      expect(notifier.lastAlertCycle.value, before);
    });

    test('varian tanpa layar penuh: id berbeda, tetap "belum siap"',
        () async {
      final notifier = PartnerOrderNotifier.instance;
      final before = notifier.lastAlertCycle.value;
      await notifier.showTestAlert(fullScreenIntent: false);
      final diag = notifier.diagnostics.value;
      expect(diag.lastAlertBookingId, 'tes-tanpa-layar-penuh');
      expect(diag.lastAlertShowOk, isFalse);
      expect(diag.lastAlertVibrateOk, isFalse);
      expect(diag.lastAlertError, contains('belum siap'));
      expect(notifier.lastAlertCycle.value, before);
    });
  });

  group('recordPoll (Phase 36, temuan 1)', () {
    test('gagal -> lastPollError terisi; sukses -> terhapus', () {
      final notifier = PartnerOrderNotifier.instance;
      notifier.recordPoll(
        at: DateTime(2026, 12, 11, 10, 40),
        error: 'Gagal memuat pesanan.',
      );
      expect(
        notifier.diagnostics.value.lastPollError,
        'Gagal memuat pesanan.',
      );
      notifier.recordPoll(
        at: DateTime(2026, 12, 11, 10, 41),
        pendingCount: 1,
        freshCount: 1,
      );
      final diag = notifier.diagnostics.value;
      expect(diag.lastPollError, isNull);
      expect(diag.lastPollPending, 1);
      expect(diag.lastPollFresh, 1);
    });
  });
}
