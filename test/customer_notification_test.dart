import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sewaan/core/customer_order_notifier.dart';

void main() {
  group('CustomerOrderNotifier - pesan per pemicu', () {
    test('mitra menerima pesanan', () {
      final message = CustomerOrderNotifier.messageForStatus(
        'accepted',
        'SWN-123',
      );
      expect(message, isNotNull);
      expect(message!.title, 'Mitra menerima pesananmu');
      expect(message.body, contains('SWN-123'));
    });
    test('mitra berangkat', () {
      final message = CustomerOrderNotifier.messageForStatus(
        'on_the_way',
        'SWN-123',
      );
      expect(message, isNotNull);
      expect(message!.title, 'Mitra berangkat ke lokasimu');
      expect(message.body, contains('SWN-123'));
    });
    test('pesanan selesai', () {
      final message = CustomerOrderNotifier.messageForStatus(
        'completed',
        'SWN-123',
      );
      expect(message, isNotNull);
      expect(message!.title, 'Pesananmu selesai');
      expect(message.body, contains('SWN-123'));
    });
    test('status lain tidak memicu notifikasi', () {
      for (final status in ['pending', 'in_progress', 'cancelled', 'unknown']) {
        expect(
          CustomerOrderNotifier.messageForStatus(status, 'SWN-123'),
          isNull,
          reason: status,
        );
      }
    });
  });
  group('CustomerOrderNotifier - channel pelanggan (versi biasa)', () {
    test('channel pelanggan memakai id sendiri', () {
      expect(CustomerOrderNotifier.channelId, 'sewaan_order_updates');
      expect(CustomerOrderNotifier.channelId, isNot('sewaan_new_order'));
      expect(CustomerOrderNotifier.channelId, isNot('sewaan_booking'));
    });
    test('channel pelanggan ber-importance default', () {
      expect(
        CustomerOrderNotifier.channel.importance,
        Importance.defaultImportance,
      );
      expect(CustomerOrderNotifier.channel.importance, isNot(Importance.high));
      expect(CustomerOrderNotifier.channel.importance, isNot(Importance.max));
    });
    test('detail notifikasi ber-importance dan prioritas default', () {
      expect(
        CustomerOrderNotifier.details.importance,
        Importance.defaultImportance,
      );
      expect(CustomerOrderNotifier.details.priority, Priority.defaultPriority);
      expect(CustomerOrderNotifier.details.priority, isNot(Priority.high));
      expect(CustomerOrderNotifier.details.priority, isNot(Priority.max));
    });
    test('tidak ada bunyi keras, getar kuat, atau lampu', () {
      expect(CustomerOrderNotifier.channel.playSound, isFalse);
      expect(CustomerOrderNotifier.channel.enableVibration, isFalse);
      expect(CustomerOrderNotifier.details.playSound, isFalse);
      expect(CustomerOrderNotifier.details.enableVibration, isFalse);
      expect(CustomerOrderNotifier.details.enableLights, isFalse);
    });
    test('polling setiap 30 detik', () {
      expect(CustomerOrderNotifier.pollInterval, const Duration(seconds: 30));
    });
  });
  group('CustomerOrderNotifier.detectUpdates', () {
    test('perubahan pending ke accepted menghasilkan satu pemberitahuan', () {
      final updates = CustomerOrderNotifier.detectUpdates(
        previousStatuses: {'SWN-1': 'pending'},
        current: [(id: 'SWN-1', status: 'accepted', code: 'SWN-123')],
      );
      expect(updates, hasLength(1));
      expect(updates.single.title, 'Mitra menerima pesananmu');
      expect(updates.single.code, 'SWN-123');
    });
    test('perubahan bertahap menghasilkan pemberitahuan berurutan', () {
      final first = CustomerOrderNotifier.detectUpdates(
        previousStatuses: {'SWN-1': 'accepted'},
        current: [(id: 'SWN-1', status: 'on_the_way', code: 'SWN-123')],
      );
      expect(first, hasLength(1));
      expect(first.single.title, 'Mitra berangkat ke lokasimu');
      final second = CustomerOrderNotifier.detectUpdates(
        previousStatuses: {'SWN-1': 'on_the_way'},
        current: [(id: 'SWN-1', status: 'completed', code: 'SWN-123')],
      );
      expect(second, hasLength(1));
      expect(second.single.title, 'Pesananmu selesai');
    });
    test('status tidak berubah tidak menghasilkan pemberitahuan', () {
      final updates = CustomerOrderNotifier.detectUpdates(
        previousStatuses: {'SWN-1': 'accepted'},
        current: [(id: 'SWN-1', status: 'accepted', code: 'SWN-123')],
      );
      expect(updates, isEmpty);
    });
    test('pesanan baru berstatus pending tidak menghasilkan pemberitahuan', () {
      final updates = CustomerOrderNotifier.detectUpdates(
        previousStatuses: {},
        current: [(id: 'SWN-1', status: 'pending', code: 'SWN-123')],
      );
      expect(updates, isEmpty);
    });
    test('hanya pesanan yang diteruskan yang diproses', () {
      final updates = CustomerOrderNotifier.detectUpdates(
        previousStatuses: {},
        current: [(id: 'SWN-1', status: 'accepted', code: 'SWN-123')],
      );
      expect(updates, hasLength(1));
      expect(updates.single.id, 'SWN-1');
    });
  });
}
