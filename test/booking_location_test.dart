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

  group('etaMinutesFromKm (Phase 19)', () {
    test('0 km tetap 1 menit (tidak pernah 0)', () {
      expect(etaMinutesFromKm(0), 1);
    });

    test('0,5 km -> 2 menit (1,2 dibulatkan ke atas)', () {
      expect(etaMinutesFromKm(0.5), 2);
    });

    test('1 km -> 3 menit (2,4 dibulatkan ke atas)', () {
      expect(etaMinutesFromKm(1), 3);
    });

    test('5 km -> 12 menit', () {
      expect(etaMinutesFromKm(5), 12);
    });

    test('25 km -> 60 menit', () {
      expect(etaMinutesFromKm(25), 60);
    });
  });

  group('etaLabel (Phase 19)', () {
    test('format label ETA', () {
      expect(etaLabel(1), 'Mitra sampai sekitar 1 menit lagi');
      expect(etaLabel(7), 'Mitra sampai sekitar 7 menit lagi');
    });
  });

  group('showEtaForStatus (Phase 19)', () {
    test('hanya accepted + on_the_way', () {
      expect(showEtaForStatus('accepted'), isTrue);
      expect(showEtaForStatus('on_the_way'), isTrue);
      expect(showEtaForStatus('in_progress'), isFalse);
      expect(showEtaForStatus('pending'), isFalse);
      expect(showEtaForStatus('completed'), isFalse);
    });
  });
}
