import 'package:flutter_test/flutter_test.dart';
import 'package:sewaan/features/booking/accept_gate.dart';

void main() {
  group('acceptBlockedByPayment (Phase 17, gate Terima non-tunai)', () {
    test('tunai tanpa klaim: TIDAK diblokir (bayar di akhir)', () {
      expect(
        acceptBlockedByPayment(
          paymentMethod: 'cash',
          hasPaymentRow: true,
          transferClaimedAt: null,
        ),
        isFalse,
      );
    });

    test('QRIS tanpa klaim: diblokir', () {
      expect(
        acceptBlockedByPayment(
          paymentMethod: 'qris',
          hasPaymentRow: true,
          transferClaimedAt: null,
        ),
        isTrue,
      );
    });

    test('transfer bank tanpa klaim: diblokir', () {
      expect(
        acceptBlockedByPayment(
          paymentMethod: 'bank_transfer',
          hasPaymentRow: true,
          transferClaimedAt: null,
        ),
        isTrue,
      );
    });

    test('QRIS sudah diklaim: TIDAK diblokir', () {
      expect(
        acceptBlockedByPayment(
          paymentMethod: 'qris',
          hasPaymentRow: true,
          transferClaimedAt: DateTime.utc(2026, 12, 11, 0, 49),
        ),
        isFalse,
      );
    });

    test('transfer sudah diklaim: TIDAK diblokir', () {
      expect(
        acceptBlockedByPayment(
          paymentMethod: 'bank_transfer',
          hasPaymentRow: true,
          transferClaimedAt: DateTime.utc(2026, 12, 11, 0, 49),
        ),
        isFalse,
      );
    });

    test('tanpa baris pembayaran (pesanan lama): TIDAK diblokir di UI', () {
      expect(
        acceptBlockedByPayment(
          paymentMethod: 'qris',
          hasPaymentRow: false,
          transferClaimedAt: null,
        ),
        isFalse,
      );
    });

    test('metode null: TIDAK diblokir', () {
      expect(
        acceptBlockedByPayment(
          paymentMethod: null,
          hasPaymentRow: true,
          transferClaimedAt: null,
        ),
        isFalse,
      );
    });

    test('pesan penjelasan menyebut QRIS/transfer dan "Saya Sudah Bayar"', () {
      expect(acceptBlockedMessage, contains('QRIS'));
      expect(acceptBlockedMessage, contains('Saya Sudah Bayar'));
      expect(acceptBlockedMessage, contains('tunai'));
    });
  });
}
