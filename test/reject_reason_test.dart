// Alasan penolakan mitra (Phase 25): Tolak dari daftar Pesanan
// WAJIB dialog alasan yang sama seperti di Detail — bukan placeholder
// 'Mitra: rejected' (bukti live 11 Des 03:07 WIB).
import 'package:flutter_test/flutter_test.dart';
import 'package:sewaan/features/partner/reject_reason.dart';

void main() {
  group('normalizeRejectReason (Phase 25)', () {
    test('alasan asli dipangkas spasi ujungnya', () {
      expect(normalizeRejectReason('  jadwal bentrok  '), 'jadwal bentrok');
    });

    test('kosong dan hanya spasi -> null', () {
      expect(normalizeRejectReason(''), isNull);
      expect(normalizeRejectReason('   '), isNull);
      expect(normalizeRejectReason(null), isNull);
    });

    test('placeholder lama -> null', () {
      expect(normalizeRejectReason('Mitra: rejected'), isNull);
      expect(normalizeRejectReason('  Mitra: rejected  '), isNull);
    });

    test('alasan lain yang menyebut rejected tetap lolos', () {
      expect(
        normalizeRejectReason('pelanggan menolak jadwal'),
        'pelanggan menolak jadwal',
      );
    });
  });

  group('transitionNote (Phase 25)', () {
    test('tolak + alasan asli -> alasan itu', () {
      expect(
        transitionNote(toStatus: 'rejected', reason: 'jadwal bentrok'),
        'jadwal bentrok',
      );
    });

    test('tolak tanpa alasan -> lempar (bukan placeholder diam-diam)', () {
      expect(
        () => transitionNote(toStatus: 'rejected'),
        throwsArgumentError,
      );
      expect(
        () => transitionNote(toStatus: 'rejected', reason: '   '),
        throwsArgumentError,
      );
      expect(
        () => transitionNote(toStatus: 'rejected', reason: 'Mitra: rejected'),
        throwsArgumentError,
      );
    });

    test('status lain memakai label default', () {
      expect(transitionNote(toStatus: 'accepted'), 'Mitra: accepted');
      expect(transitionNote(toStatus: 'on_the_way'), 'Mitra: on_the_way');
      expect(transitionNote(toStatus: 'completed'), 'Mitra: completed');
    });
  });
}
