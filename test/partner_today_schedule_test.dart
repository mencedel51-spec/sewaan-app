import 'package:flutter_test/flutter_test.dart';
import 'package:sewaan/features/partner/partner_today_schedule.dart';

void main() {
  // Kamis, 10 Des 2026 pukul 13.00 WIB == 06.00 UTC.
  final now = DateTime.utc(2026, 12, 10, 6, 0);
  const partnerId = 'partner-1';
  const otherPartnerId = 'partner-2';

  Map<String, dynamic> booking({
    required String id,
    required String partner,
    required String scheduledAt,
    String status = 'accepted',
  }) => <String, dynamic>{
    'id': id,
    'partner_id': partner,
    'scheduled_at': scheduledAt,
    'status': status,
  };

  group('filterPartnerTodayBookings', () {
    test('hanya pesanan hari ini (WIB) yang tampil', () {
      final result = filterPartnerTodayBookings(
        <Map<String, dynamic>>[
          booking(
            id: 'today',
            partner: partnerId,
            scheduledAt: '2026-12-10T02:00:00Z',
          ),
          booking(
            id: 'yesterday',
            partner: partnerId,
            scheduledAt: '2026-12-09T16:00:00Z',
          ),
          booking(
            id: 'tomorrow',
            partner: partnerId,
            scheduledAt: '2026-12-10T18:00:00Z',
          ),
        ],
        partnerId: partnerId,
        now: now,
      );
      expect(result.map((b) => b['id']).toList(), <String>['today']);
    });

    test('batas WIB: 03.00 WIB masuk, 00.00 WIB besok tidak', () {
      // 2026-12-09T20:00:00Z == 10 Des 03.00 WIB (masuk).
      // 2026-12-10T17:00:00Z == 11 Des 00.00 WIB (tidak masuk).
      // 2026-12-09T16:59:00Z == 9 Des 23.59 WIB (tidak masuk).
      final result = filterPartnerTodayBookings(
        <Map<String, dynamic>>[
          booking(
            id: 'early-wib',
            partner: partnerId,
            scheduledAt: '2026-12-09T20:00:00Z',
          ),
          booking(
            id: 'next-midnight',
            partner: partnerId,
            scheduledAt: '2026-12-10T17:00:00Z',
          ),
          booking(
            id: 'late-yesterday',
            partner: partnerId,
            scheduledAt: '2026-12-09T16:59:00Z',
          ),
        ],
        partnerId: partnerId,
        now: now,
      );
      expect(result.map((b) => b['id']).toList(), <String>['early-wib']);
    });

    test('pesanan mitra lain tidak bocor', () {
      final result = filterPartnerTodayBookings(
        <Map<String, dynamic>>[
          booking(
            id: 'mine',
            partner: partnerId,
            scheduledAt: '2026-12-10T02:00:00Z',
          ),
          booking(
            id: 'theirs',
            partner: otherPartnerId,
            scheduledAt: '2026-12-10T03:00:00Z',
          ),
        ],
        partnerId: partnerId,
        now: now,
      );
      expect(result.map((b) => b['id']).toList(), <String>['mine']);
    });

    test('diurutkan jam menaik (paling dekat dulu)', () {
      final result = filterPartnerTodayBookings(
        <Map<String, dynamic>>[
          booking(
            id: 'late',
            partner: partnerId,
            scheduledAt: '2026-12-10T09:00:00Z',
          ),
          booking(
            id: 'early',
            partner: partnerId,
            scheduledAt: '2026-12-10T01:00:00Z',
          ),
          booking(
            id: 'mid',
            partner: partnerId,
            scheduledAt: '2026-12-10T05:00:00Z',
          ),
        ],
        partnerId: partnerId,
        now: now,
      );
      expect(result.map((b) => b['id']).toList(), <String>[
        'early',
        'mid',
        'late',
      ]);
    });

    test('pesanan selesai/batal hari ini tetap tampil', () {
      final result = filterPartnerTodayBookings(
        <Map<String, dynamic>>[
          booking(
            id: 'done',
            partner: partnerId,
            scheduledAt: '2026-12-10T01:00:00Z',
            status: 'completed',
          ),
          booking(
            id: 'cancelled',
            partner: partnerId,
            scheduledAt: '2026-12-10T02:00:00Z',
            status: 'cancelled',
          ),
        ],
        partnerId: partnerId,
        now: now,
      );
      expect(result.map((b) => b['id']).toList(), <String>[
        'done',
        'cancelled',
      ]);
    });

    test('tanpa scheduled_at yang valid tidak ikut', () {
      final result = filterPartnerTodayBookings(
        <Map<String, dynamic>>[
          booking(
            id: 'ok',
            partner: partnerId,
            scheduledAt: '2026-12-10T02:00:00Z',
          ),
          <String, dynamic>{'id': 'no-time', 'partner_id': partnerId},
          booking(
            id: 'bad-time',
            partner: partnerId,
            scheduledAt: 'bukan-tanggal',
          ),
        ],
        partnerId: partnerId,
        now: now,
      );
      expect(result.map((b) => b['id']).toList(), <String>['ok']);
    });

    test('daftar asal tidak diubah', () {
      final input = <Map<String, dynamic>>[
        booking(
          id: 'late',
          partner: partnerId,
          scheduledAt: '2026-12-10T09:00:00Z',
        ),
        booking(
          id: 'early',
          partner: partnerId,
          scheduledAt: '2026-12-10T01:00:00Z',
        ),
      ];
      final result = filterPartnerTodayBookings(
        input,
        partnerId: partnerId,
        now: now,
      );
      expect(result.map((b) => b['id']).toList(), <String>['early', 'late']);
      expect(input.map((b) => b['id']).toList(), <String>['late', 'early']);
    });
  });

  group('penanda dan label WIB', () {
    test('selesai dan batal ditandai selesai, lainnya tidak', () {
      expect(isFinishedBookingStatus('completed'), isTrue);
      expect(isFinishedBookingStatus('cancelled'), isTrue);
      expect(isFinishedBookingStatus('pending'), isFalse);
      expect(isFinishedBookingStatus('accepted'), isFalse);
      expect(isFinishedBookingStatus('in_progress'), isFalse);
    });

    test('label jam memakai WIB, bukan UTC', () {
      expect(scheduleTimeLabel(DateTime.utc(2026, 12, 10, 2, 30)), '09:30');
      expect(scheduleTimeLabel(DateTime.utc(2026, 12, 9, 20, 5)), '03:05');
    });

    test('label tanggal memakai WIB', () {
      expect(scheduleDateLabel(now), '10 Des 2026');
      expect(
        scheduleDateLabel(DateTime.utc(2026, 12, 9, 20, 0)),
        '10 Des 2026',
      );
    });

    test('nama pelanggan kosong diganti Pelanggan', () {
      expect(customerDisplayName('  Rina  '), 'Rina');
      expect(customerDisplayName(''), 'Pelanggan');
      expect(customerDisplayName(null), 'Pelanggan');
    });
  });
}
