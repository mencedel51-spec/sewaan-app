import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sewaan/core/partner_order_notifier.dart';

void main() {
  group('PartnerOrderNotifier channel (Phase 26: v3 + jalur alarm)', () {
    test('channel aktif adalah v3 (bukan channel lama yang mungkin bisu)',
        () {
      expect(PartnerOrderNotifier.channelId, 'sewaan_new_order_v3');
      expect(
        PartnerOrderNotifier.legacyChannelIds,
        containsAll(['sewaan_new_order', 'sewaan_new_order_v2']),
      );
      expect(
        PartnerOrderNotifier.legacyChannelIds,
        isNot(contains(PartnerOrderNotifier.channelId)),
      );
    });

    test('channel v3: importance max + suara + getar + jalur alarm', () {
      final channel = PartnerOrderNotifier.channel;
      expect(channel.id, 'sewaan_new_order_v3');
      expect(channel.importance, Importance.max);
      expect(channel.playSound, isTrue);
      expect(channel.enableVibration, isTrue);
      // Lapis 1: suara lewat STREAM_ALARM — mode senyap biasa tidak
      // membisukannya, dan alarm selalu lolos DND.
      expect(channel.audioAttributesUsage, AudioAttributesUsage.alarm);
    });

    test('pola getar eksplisit, tidak kosong, mulai langsung (0)', () {
      final pattern = PartnerOrderNotifier.vibrationPattern;
      expect(pattern, isNotEmpty);
      expect(pattern.first, 0);
      // Minimal dua kali getar supaya terasa.
      expect(pattern.where((v) => v > 0).length, greaterThanOrEqualTo(2));
      expect(PartnerOrderNotifier.channel.vibrationPattern, pattern);
    });

    test('detail notifikasi orderan baru memakai channel v3 + alarm', () {
      final details = PartnerOrderNotifier.newOrderDetails;
      expect(details.channelId, 'sewaan_new_order_v3');
      expect(details.importance, Importance.max);
      expect(details.priority, Priority.high);
      expect(details.playSound, isTrue);
      expect(details.enableVibration, isTrue);
      expect(details.vibrationPattern, PartnerOrderNotifier.vibrationPattern);
      expect(details.audioAttributesUsage, AudioAttributesUsage.alarm);
    });
  });

  group('PartnerOrderNotifier detail ojol (Phase 29)', () {
    test('orderan baru: ongoing + full-screen + kategori alarm', () {
      final details = PartnerOrderNotifier.newOrderDetails;
      expect(details.ongoing, isTrue);
      expect(details.fullScreenIntent, isTrue);
      expect(details.category, AndroidNotificationCategory.alarm);
    });

    test('orderan baru: tombol TERIMA / TOLAK, tidak langsung hilang', () {
      final actions = PartnerOrderNotifier.newOrderDetails.actions;
      expect(actions, isNotNull);
      expect(actions!.length, 2);
      expect(actions[0].id, PartnerOrderNotifier.acceptActionId);
      expect(actions[0].title, 'Terima');
      expect(actions[1].id, PartnerOrderNotifier.rejectActionId);
      expect(actions[1].title, 'Tolak');
      // Ketuk aksi MEMBUKA aplikasi; notifikasi baru hilang bila
      // aplikasi membatalkannya (diterima/ditolak/tidak pending).
      for (final action in actions) {
        expect(action.showsUserInterface, isTrue);
        expect(action.cancelNotification, isFalse);
      }
    });

    test('kotak masuk (Phase 28) BUKAN detail ojol: bisa di-swipe', () {
      final details = PartnerOrderNotifier.inboxDetails;
      expect(details.channelId, 'sewaan_new_order_v3');
      expect(details.ongoing, isFalse);
      expect(details.fullScreenIntent, isFalse);
      expect(details.actions, isNull);
    });

    test('pendingAction awalnya kosong', () {
      expect(PartnerOrderNotifier.instance.pendingAction.value, isNull);
    });
  });

  group('notificationIdForBooking (Phase 29)', () {
    test('stabil: UUID yang sama selalu ID yang sama', () {
      const id = '5f5acc6c-1111-2222-3333-444455556666';
      expect(
        notificationIdForBooking(id),
        notificationIdForBooking(id),
      );
      expect(
        notificationIdForBooking(id),
        int.parse('5f5acc6c', radix: 16),
      );
    });

    test('ID berbeda -> notifikasi berbeda', () {
      expect(
        notificationIdForBooking('5f5acc6c-1111-2222-3333-444455556666'),
        isNot(
          notificationIdForBooking('aaaaaaaa-1111-2222-3333-444455556666'),
        ),
      );
    });

    test('ID pendek / bukan UUID -> fallback hashCode, tanpa throw', () {
      expect(
        notificationIdForBooking('abc'),
        'abc'.hashCode.abs(),
      );
      expect(notificationIdForBooking(''), isA<int>());
      expect(notificationIdForBooking(''), greaterThanOrEqualTo(0));
    });
  });

  group('parseOrderAction (Phase 29)', () {
    test('payload + TERIMA -> accept', () {
      final action = parseOrderAction(
        payload: 'booking:abc-123',
        actionId: 'terima',
      );
      expect(action, isNotNull);
      expect(action!.kind, OrderActionKind.accept);
      expect(action.bookingId, 'abc-123');
    });

    test('payload + TOLAK -> reject', () {
      final action = parseOrderAction(
        payload: 'booking:abc-123',
        actionId: 'tolak',
      );
      expect(action!.kind, OrderActionKind.reject);
      expect(action.bookingId, 'abc-123');
    });

    test('payload tanpa actionId (ketuk badan) -> open', () {
      final action = parseOrderAction(
        payload: 'booking:abc-123',
        actionId: null,
      );
      expect(action!.kind, OrderActionKind.open);
    });

    test('actionId tidak dikenal -> open (bukan crash)', () {
      final action = parseOrderAction(
        payload: 'booking:abc-123',
        actionId: 'tidak-ada',
      );
      expect(action!.kind, OrderActionKind.open);
    });

    test('payload kosong / bukan booking -> null (diabaikan)', () {
      expect(
        parseOrderAction(payload: null, actionId: 'terima'),
        isNull,
      );
      expect(
        parseOrderAction(payload: 'lain:abc', actionId: 'terima'),
        isNull,
      );
      expect(
        parseOrderAction(payload: 'booking:', actionId: 'terima'),
        isNull,
      );
    });

    test('orderActionPayload membentuk booking:<id>', () {
      expect(orderActionPayload('abc-123'), 'booking:abc-123');
    });
  });
}
