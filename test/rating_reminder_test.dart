import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sewaan/features/review/rating_reminder.dart';

void main() {
  group('ratingReminderDue (Phase 20)', () {
    final now = DateTime(2026, 12, 11, 12, 0);

    test('selesai 25 jam lalu, belum dinilai, belum diingatkan -> due', () {
      expect(
        ratingReminderDue(
          completedAt: now.subtract(const Duration(hours: 25)),
          hasReview: false,
          reminderSent: false,
          now: now,
        ),
        isTrue,
      );
    });

    test('tepat 24 jam -> due', () {
      expect(
        ratingReminderDue(
          completedAt: now.subtract(const Duration(hours: 24)),
          hasReview: false,
          reminderSent: false,
          now: now,
        ),
        isTrue,
      );
    });

    test('selesai 23 jam lalu -> belum due', () {
      expect(
        ratingReminderDue(
          completedAt: now.subtract(const Duration(hours: 23)),
          hasReview: false,
          reminderSent: false,
          now: now,
        ),
        isFalse,
      );
    });

    test('sudah dinilai -> tidak due', () {
      expect(
        ratingReminderDue(
          completedAt: now.subtract(const Duration(days: 3)),
          hasReview: true,
          reminderSent: false,
          now: now,
        ),
        isFalse,
      );
    });

    test('sudah pernah diingatkan -> tidak due lagi (sekali saja)', () {
      expect(
        ratingReminderDue(
          completedAt: now.subtract(const Duration(days: 3)),
          hasReview: false,
          reminderSent: true,
          now: now,
        ),
        isFalse,
      );
    });

    test('completedAt null -> tidak due (jangan menebak)', () {
      expect(
        ratingReminderDue(
          completedAt: null,
          hasReview: false,
          reminderSent: false,
          now: now,
        ),
        isFalse,
      );
    });
  });

  group('ratingReminder text (Phase 20)', () {
    test('judul + isi menyebut kode pesanan', () {
      expect(ratingReminderTitle('SWN-1'), contains('penilaian'));
      expect(ratingReminderBody('SWN-1'), contains('SWN-1'));
    });
  });

  group('RatingReminderStore (Phase 20)', () {
    test('load kosong bila belum pernah disimpan', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      expect(await RatingReminderStore.load(), isEmpty);
    });

    test('markSent lalu load mengembalikan ID itu', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      await RatingReminderStore.markSent('b1');
      expect(await RatingReminderStore.load(), ['b1']);
    });

    test('markSent dua kali untuk ID sama -> tetap satu', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      await RatingReminderStore.markSent('b1');
      await RatingReminderStore.markSent('b1');
      expect(await RatingReminderStore.load(), ['b1']);
    });
  });
}
