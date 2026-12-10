import 'package:flutter_test/flutter_test.dart';
import 'package:sewaan/features/booking/booking_location.dart';

void main() {
  group('hasOrderPin', () {
    test('true bila kedua koordinat ada', () {
      expect(hasOrderPin(-6.1541, 106.6291), isTrue);
    });

    test('false bila salah satu null', () {
      expect(hasOrderPin(null, 106.6291), isFalse);
      expect(hasOrderPin(-6.1541, null), isFalse);
      expect(hasOrderPin(null, null), isFalse);
    });
  });

  group('navigationDestination', () {
    test('pin menang atas alamat tertulis', () {
      expect(
        navigationDestination(
          latitude: -6.1541,
          longitude: 106.6291,
          address: 'Gang Melati No. 12',
        ),
        '-6.154100,106.629100',
      );
    });

    test('tanpa pin -> alamat tertulis', () {
      expect(
        navigationDestination(
          address: 'Gang Melati No. 12',
        ),
        'Gang Melati No. 12',
      );
    });

    test('pin setengah (satu koordinat) -> alamat tertulis', () {
      expect(
        navigationDestination(
          latitude: -6.1541,
          address: 'Gang Melati No. 12',
        ),
        'Gang Melati No. 12',
      );
    });

    test('tanpa pin dan tanpa alamat -> null', () {
      expect(
        navigationDestination(address: '   '),
        isNull,
      );
    });
  });

  group('formatPin', () {
    test('lima desimal, dipisah koma + spasi', () {
      expect(formatPin(-6.1541, 106.6291), '-6.15410, 106.62910');
    });
  });
}
