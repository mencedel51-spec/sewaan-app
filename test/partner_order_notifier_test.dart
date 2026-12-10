import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sewaan/core/partner_order_notifier.dart';

void main() {
  group('PartnerOrderNotifier channel (Phase 18b)', () {
    test('channel aktif adalah v2 (bukan channel lama yang mungkin bisu)',
        () {
      expect(PartnerOrderNotifier.channelId, 'sewaan_new_order_v2');
      expect(PartnerOrderNotifier.legacyChannelId, 'sewaan_new_order');
      expect(
        PartnerOrderNotifier.channelId,
        isNot(PartnerOrderNotifier.legacyChannelId),
      );
    });

    test('channel v2: importance max + suara + getar', () {
      final channel = PartnerOrderNotifier.channel;
      expect(channel.id, 'sewaan_new_order_v2');
      expect(channel.importance, Importance.max);
      expect(channel.playSound, isTrue);
      expect(channel.enableVibration, isTrue);
    });

    test('pola getar eksplisit, tidak kosong, mulai langsung (0)', () {
      final pattern = PartnerOrderNotifier.vibrationPattern;
      expect(pattern, isNotEmpty);
      expect(pattern.first, 0);
      // Minimal dua kali getar supaya terasa.
      expect(pattern.where((v) => v > 0).length, greaterThanOrEqualTo(2));
      expect(PartnerOrderNotifier.channel.vibrationPattern, pattern);
    });

    test('detail notifikasi orderan baru memakai channel v2', () {
      final details = PartnerOrderNotifier.newOrderDetails;
      expect(details.channelId, 'sewaan_new_order_v2');
      expect(details.importance, Importance.max);
      expect(details.priority, Priority.high);
      expect(details.playSound, isTrue);
      expect(details.enableVibration, isTrue);
      expect(details.vibrationPattern, PartnerOrderNotifier.vibrationPattern);
    });
  });
}
