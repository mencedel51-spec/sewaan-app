import 'package:flutter_test/flutter_test.dart';
import 'package:sewaan/features/booking/order_help.dart';

void main() {
  group('shouldShowHelpButton', () {
    test('tampil di pesanan aktif', () {
      for (final s in <String>[
        'pending',
        'accepted',
        'on_the_way',
        'in_progress',
      ]) {
        expect(shouldShowHelpButton(s), isTrue, reason: s);
      }
    });

    test('tidak tampil di pesanan selesai/batal/ditolak/sengketa', () {
      for (final s in <String>[
        'completed',
        'cancelled',
        'rejected',
        'disputed',
      ]) {
        expect(shouldShowHelpButton(s), isFalse, reason: s);
      }
    });

    test('tidak tampil untuk status tak dikenal', () {
      expect(shouldShowHelpButton(''), isFalse);
      expect(shouldShowHelpButton('selesai'), isFalse);
    });
  });

  group('helpChatRouteFor', () {
    test('pelanggan -> chat bantuan konsumen', () {
      expect(helpChatRouteFor(isPartner: false), '/customer/chat/bantuan');
    });

    test('mitra -> chat bantuan mitra', () {
      expect(helpChatRouteFor(isPartner: true), '/partner/chat/bantuan');
    });
  });
}
