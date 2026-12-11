import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sewaan/core/pin_confirmation.dart';
import 'package:sewaan/features/kontrakan/kontrakan_survey.dart';

void main() {
  group('jadwal survei kontrakan (Phase 37)', () {
    final now = DateTime(2026, 12, 11, 17, 30); // Jumat sore

    test('keadaan jadwal diturunkan dari kolom + pengusul', () {
      expect(
        surveyScheduleState(
          proposedAt: null,
          proposedBy: null,
          agreedAt: null,
          myUserId: 'saya',
        ),
        SurveyScheduleState.none,
      );
      expect(
        surveyScheduleState(
          proposedAt: DateTime(2026, 12, 13, 10),
          proposedBy: 'saya',
          agreedAt: null,
          myUserId: 'saya',
        ),
        SurveyScheduleState.waitingOther,
      );
      expect(
        surveyScheduleState(
          proposedAt: DateTime(2026, 12, 13, 10),
          proposedBy: 'dia',
          agreedAt: null,
          myUserId: 'saya',
        ),
        SurveyScheduleState.waitingMe,
      );
      expect(
        surveyScheduleState(
          proposedAt: DateTime(2026, 12, 13, 10),
          proposedBy: 'dia',
          agreedAt: DateTime(2026, 12, 13, 10),
          myUserId: 'saya',
        ),
        SurveyScheduleState.agreed,
      );
    });

    test('hanya alur survei + status berjalan yang bisa diubah', () {
      expect(
        canEditSurveySchedule(flow: 'survey', status: 'menunggu_survei'),
        isTrue,
      );
      expect(
        canEditSurveySchedule(flow: 'survey', status: 'menunggu_bayar'),
        isTrue,
      );
      expect(canEditSurveySchedule(flow: 'survey', status: 'deal'), isFalse);
      expect(
        canEditSurveySchedule(flow: 'direct', status: 'menunggu_survei'),
        isFalse,
      );
    });

    test('validasi pilihan: besok s.d. +14 hari, jam 08-17', () {
      expect(validateSurveyChoice(DateTime(2026, 12, 12, 10), now), isNull);
      expect(validateSurveyChoice(DateTime(2026, 12, 25, 17), now), isNull);
      expect(
        validateSurveyChoice(DateTime(2026, 12, 11, 16), now),
        contains('besok'),
      );
      expect(
        validateSurveyChoice(DateTime(2026, 12, 26, 10), now),
        contains('14 hari'),
      );
      expect(
        validateSurveyChoice(DateTime(2026, 12, 12, 19), now),
        contains('08.00'),
      );
      expect(
        validateSurveyChoice(DateTime(2026, 12, 12, 7), now),
        contains('08.00'),
      );
    });

    test('label jadwal Bahasa Indonesia', () {
      // 13 Des 2026 = Minggu.
      expect(
        surveyScheduleLabel(DateTime(2026, 12, 13, 10)),
        'Minggu, 13 Des 2026 • 10.00',
      );
    });

    test('pengingat 2 jam sebelum, null bila sudah lewat', () {
      final agreed = DateTime(2026, 12, 13, 10);
      expect(
        surveyReminderTime(agreed, now),
        DateTime(2026, 12, 13, 8),
      );
      expect(
        surveyReminderTime(agreed, DateTime(2026, 12, 13, 9)),
        isNull,
      );
    });

    test('migrasi 0035: kolom + RPC dengan validasi lengkap', () {
      final sql = File(
        'supabase/migrations/0035_kontrakan_survey_schedule.sql',
      ).readAsStringSync();
      expect(sql, contains('survey_proposed_at'));
      expect(sql, contains('survey_proposed_by'));
      expect(sql, contains('survey_agreed_at'));
      expect(sql, contains('kontrakan_survey_schedule'));
      expect(sql, contains('security definer'));
      expect(sql, contains("v_order.flow <> 'survey'"));
      expect(sql, contains('survey_proposed_by = v_uid'));
    });
  });

  group('konfirmasi pin checkout (Phase 37)', () {
    test('pin belum dikonfirmasi menghalangi submit', () {
      expect(pinAllowsSubmit(hasPin: false, pinConfirmed: false), isTrue);
      expect(pinAllowsSubmit(hasPin: true, pinConfirmed: false), isFalse);
      expect(pinAllowsSubmit(hasPin: true, pinConfirmed: true), isTrue);
    });

    test('peringatan akurasi GPS buruk di atas 30 meter', () {
      expect(pinAccuracyIsPoor(null), isFalse);
      expect(pinAccuracyIsPoor(10), isFalse);
      expect(pinAccuracyIsPoor(30), isFalse);
      expect(pinAccuracyIsPoor(45), isTrue);
      expect(pinAccuracyWarning(45), contains('45 meter'));
      expect(pinAccuracyWarning(10), isNull);
    });
  });
}
