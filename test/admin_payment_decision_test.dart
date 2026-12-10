// parsePaymentDecision (Phase 23): hasil RPC admin_set_payment_status
// harus 'ok' — selain itu lempar, supaya sukses palsu tidak mungkin.
import 'package:flutter_test/flutter_test.dart';
import 'package:sewaan/features/admin/admin_service.dart';

void main() {
  group('parsePaymentDecision (Phase 23)', () {
    test('ok:true lolos dan mengembalikan map', () {
      final res = parsePaymentDecision(
        {'ok': true, 'booking_cancelled': true, 'booking_note': null},
        'Konfirmasi pembayaran',
      );
      expect(res['booking_cancelled'], isTrue);
    });

    test('ok:false lempar dengan alasan server', () {
      expect(
        () => parsePaymentDecision(
          {'ok': false, 'reason': 'NOT_ADMIN'},
          'Konfirmasi pembayaran',
        ),
        throwsA(
          isA<Exception>().having(
            (e) => e.toString(),
            'pesan',
            contains('NOT_ADMIN'),
          ),
        ),
      );
    });

    test('hasil kosong/bukan map lempar (bukan sukses palsu)', () {
      expect(
        () => parsePaymentDecision(null, 'Penolakan pembayaran'),
        throwsA(isA<Exception>()),
      );
      expect(
        () => parsePaymentDecision({'payment': {}}, 'Penolakan pembayaran'),
        throwsA(isA<Exception>()),
      );
    });
  });
}
