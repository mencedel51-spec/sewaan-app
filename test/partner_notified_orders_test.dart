import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sewaan/core/partner_notified_orders.dart';

void main() {
  group('freshPendingIds (Phase 18)', () {
    test('belum ada yang dinotifikasi: semua pending itu baru', () {
      expect(
        freshPendingIds(
          pendingIds: {'a', 'b'},
          notifiedIds: {},
        ),
        {'a', 'b'},
      );
    });

    test('sebagian sudah dinotifikasi: hanya yang baru dibunyikan', () {
      expect(
        freshPendingIds(
          pendingIds: {'a', 'b', 'c'},
          notifiedIds: {'a'},
        ),
        {'b', 'c'},
      );
    });

    test('semua sudah dinotifikasi: tidak ada yang dibunyikan ulang', () {
      expect(
        freshPendingIds(
          pendingIds: {'a', 'b'},
          notifiedIds: {'a', 'b'},
        ),
        isEmpty,
      );
    });

    test('pesanan yang sudah tidak pending tidak dihitung', () {
      expect(
        freshPendingIds(
          pendingIds: {'b'},
          notifiedIds: {'a', 'b'},
        ),
        isEmpty,
      );
    });
  });

  group('mergeNotifiedIds (Phase 18)', () {
    test('menambah ID baru tanpa duplikat, urutan lama dipertahankan', () {
      expect(
        mergeNotifiedIds(existing: ['a', 'b'], fresh: ['c', 'a']),
        ['a', 'b', 'c'],
      );
    });

    test('memangkas ke maxKeep terakhir', () {
      expect(
        mergeNotifiedIds(
          existing: ['a', 'b', 'c'],
          fresh: ['d', 'e'],
          maxKeep: 3,
        ),
        ['c', 'd', 'e'],
      );
    });

    test('daftar kosong + fresh = fresh itu sendiri', () {
      expect(
        mergeNotifiedIds(existing: [], fresh: ['x']),
        ['x'],
      );
    });
  });

  group('stillPendingAlertedIds + staleAlertedIds (Phase 29)', () {
    test('masih pending + sudah dinotifikasi -> diingatkan ulang', () {
      expect(
        stillPendingAlertedIds(
          pendingIds: {'a', 'b', 'c'},
          notifiedIds: {'a', 'd'},
        ),
        {'a'},
      );
    });

    test('sudah tidak pending + sudah dinotifikasi -> batalkan', () {
      expect(
        staleAlertedIds(
          pendingIds: {'b'},
          notifiedIds: {'a', 'b'},
        ),
        {'a'},
      );
    });

    test('tidak ada yang basi bila semua masih pending', () {
      expect(
        staleAlertedIds(
          pendingIds: {'a', 'b'},
          notifiedIds: {'a', 'b'},
        ),
        isEmpty,
      );
    });
  });

  group('shouldRepeatAlert (Phase 29)', () {
    test('boleh ulang sampai 10x total (termasuk peringatan pertama)', () {
      expect(shouldRepeatAlert(alertCount: 0), isTrue);
      expect(shouldRepeatAlert(alertCount: 1), isTrue);
      expect(shouldRepeatAlert(alertCount: 9), isTrue);
      expect(shouldRepeatAlert(alertCount: 10), isFalse);
      expect(shouldRepeatAlert(alertCount: 11), isFalse);
      expect(maxNewOrderAlerts, 10);
    });
  });

  group('PartnerNotifiedOrderStore (Phase 18)', () {
    test('load kosong bila belum pernah disimpan', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      expect(await PartnerNotifiedOrderStore.load(), isEmpty);
    });

    test('save lalu load mengembalikan daftar yang sama', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      await PartnerNotifiedOrderStore.save(['a', 'b']);
      expect(await PartnerNotifiedOrderStore.load(), ['a', 'b']);
    });

    test('save menimpa daftar lama', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{
        PartnerNotifiedOrderStore.key: ['lama'],
      });
      await PartnerNotifiedOrderStore.save(['baru']);
      expect(await PartnerNotifiedOrderStore.load(), ['baru']);
    });
  });
}
