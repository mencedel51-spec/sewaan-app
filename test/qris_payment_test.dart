import 'package:flutter_test/flutter_test.dart';
import 'package:sewaan/features/payment/qris_payment.dart';

void main() {
  group('checkoutPaymentMethods', () {
    test('hanya Tunai + QRIS', () {
      expect(checkoutPaymentMethods, ['cash', 'qris']);
    });

    test('transfer bank tidak ditawarkan di checkout', () {
      expect(isCheckoutPaymentMethod('bank_transfer'), isFalse);
      expect(isCheckoutPaymentMethod('cash'), isTrue);
      expect(isCheckoutPaymentMethod('qris'), isTrue);
    });
  });

  group('qrisMerchantName / qrisGateway / qrisQrAsset', () {
    test('merchant dan gateway sesuai keputusan yang dikunci', () {
      expect(qrisMerchantName, 'SEWAAN - HOME SERVICE');
      expect(qrisGateway, 'shopee');
      expect(qrisQrAsset, 'assets/qris/qris-sewaan-home-service.jpg');
    });
  });

  group('qrisIdempotencyKey', () {
    test('format booking:qris:1', () {
      expect(qrisIdempotencyKey('abc-123'), 'abc-123:qris:1');
    });
  });

  group('resolveQrisQrUrl', () {
    test('null / kosong / whitespace -> null (pakai aset bundel)', () {
      expect(resolveQrisQrUrl(null), isNull);
      expect(resolveQrisQrUrl(''), isNull);
      expect(resolveQrisQrUrl('   '), isNull);
    });

    test('URL dipangkas spasi dan dipakai apa adanya', () {
      expect(
        resolveQrisQrUrl('  https://contoh.id/qr.jpg  '),
        'https://contoh.id/qr.jpg',
      );
    });
  });

  group('resolveQrisPaymentState', () {
    test('belum ada pembayaran -> needsCreation', () {
      expect(
        resolveQrisPaymentState(
          hasQrisPayment: false,
          hasOtherPayment: false,
        ),
        QrisPaymentState.needsCreation,
      );
    });

    test('sudah ada QRIS -> existingQris', () {
      expect(
        resolveQrisPaymentState(
          hasQrisPayment: true,
          hasOtherPayment: false,
        ),
        QrisPaymentState.existingQris,
      );
    });

    test('metode lain sudah dipilih -> otherMethodChosen', () {
      expect(
        resolveQrisPaymentState(
          hasQrisPayment: false,
          hasOtherPayment: true,
        ),
        QrisPaymentState.otherMethodChosen,
      );
    });

    test('QRIS menang bila keduanya ada (tidak mungkin di v1)', () {
      expect(
        resolveQrisPaymentState(
          hasQrisPayment: true,
          hasOtherPayment: true,
        ),
        QrisPaymentState.existingQris,
      );
    });
  });
}
