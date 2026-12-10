import 'package:flutter_test/flutter_test.dart';
import 'package:sewaan/core/order_alert_cycle.dart';

void main() {
  group('Hitung mundur putaran peringatan (Phase 31)', () {
    test('satu putaran = 30 detik', () {
      expect(alertCycleSeconds, 30);
    });

    test('remainingInCycle: penuh saat mulai, berkurang per detik', () {
      final start = DateTime(2026, 12, 11, 5, 0, 0);
      expect(
        remainingInCycle(cycleStartedAt: start, now: start),
        30,
      );
      expect(
        remainingInCycle(
          cycleStartedAt: start,
          now: start.add(const Duration(seconds: 5)),
        ),
        25,
      );
      expect(
        remainingInCycle(
          cycleStartedAt: start,
          now: start.add(const Duration(seconds: 29)),
        ),
        1,
      );
    });

    test('remainingInCycle: dijepit 0..30 (tidak negatif, tidak lebih)',
        () {
      final start = DateTime(2026, 12, 11, 5, 0, 0);
      expect(
        remainingInCycle(
          cycleStartedAt: start,
          now: start.add(const Duration(seconds: 30)),
        ),
        0,
      );
      expect(
        remainingInCycle(
          cycleStartedAt: start,
          now: start.add(const Duration(minutes: 5)),
        ),
        0,
      );
      // Jam mundur (clock skew): tetap penuh, bukan > 30.
      expect(
        remainingInCycle(
          cycleStartedAt: start,
          now: start.subtract(const Duration(seconds: 10)),
        ),
        30,
      );
    });

    test('countdownLabel: "Sisa X detik"', () {
      expect(countdownLabel(30), 'Sisa 30 detik');
      expect(countdownLabel(25), 'Sisa 25 detik');
      expect(countdownLabel(1), 'Sisa 1 detik');
      expect(countdownLabel(0), 'Sisa 0 detik');
    });

    test('newOrderBody: total + Sisa 30 detik + ajakan ketuk', () {
      final body = newOrderBody(totalLabel: 'Rp75.000');
      expect(body, contains('Rp75.000'));
      expect(body, contains('Sisa 30 detik'));
      expect(body, contains('ketuk untuk melihat pesanan'));
    });

    test('AlertCycleEvent: sama bila booking + waktu sama', () {
      // DateTime tidak punya konstruktor const — pakai instance biasa.
      final t = DateTime(2026, 12, 11, 5, 0, 0);
      expect(
        AlertCycleEvent(bookingId: 'a', startedAt: t),
        isNot(AlertCycleEvent(bookingId: 'b', startedAt: t)),
      );
      expect(
        AlertCycleEvent(bookingId: 'a', startedAt: t),
        AlertCycleEvent(bookingId: 'a', startedAt: t),
      );
    });
  });
}
