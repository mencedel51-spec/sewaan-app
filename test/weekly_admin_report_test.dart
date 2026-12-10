import 'package:flutter_test/flutter_test.dart';
import 'package:sewaan/features/admin/weekly_report.dart';

void main() {
  // Kamis, 10 Des 2026 pukul 14.33 WIB == 07.33 UTC.
  final now = DateTime.utc(2026, 12, 10, 7, 33);
  final week = weekContaining(now);

  Map<String, dynamic> booking({
    required String id,
    required String status,
    String? completedAt,
    String? updatedAt,
  }) {
    return <String, dynamic>{
      'id': id,
      'booking_code': 'SWN-$id',
      'status': status,
      'completed_at': completedAt,
      'updated_at': updatedAt,
    };
  }

  Map<String, dynamic> partner({required String id, String? createdAt}) {
    return <String, dynamic>{
      'id': id,
      'business_name': 'Mitra $id',
      'created_at': createdAt,
    };
  }

  Map<String, dynamic> complaint({required String id, String? createdAt}) {
    return <String, dynamic>{
      'id': id,
      'category': 'pembayaran',
      'filed_by': 'pelanggan-$id',
      'status': 'open',
      'created_at': createdAt,
    };
  }

  test('weekContaining returns the Monday-Sunday WIB week of 10 Dec 2026', () {
    expect(week.monday, DateTime.utc(2026, 12, 7));
    expect(week.sunday, DateTime.utc(2026, 12, 13));
    expect(weekLabel(week.monday), 'Senin, 7 – Minggu, 13 Des 2026');
  });

  test('Monday 00:00 WIB is in the week, previous Sunday 23:59 WIB is not', () {
    // Senin, 7 Des 2026 pukul 00.00 WIB == Minggu, 6 Des 17.00 UTC.
    expect(week.contains(DateTime.utc(2026, 12, 6, 17)), isTrue);
    // Minggu, 6 Des 2026 pukul 23.59 WIB == Minggu, 6 Des 16.59 UTC.
    expect(week.contains(DateTime.utc(2026, 12, 6, 16, 59)), isFalse);
  });

  test('Sunday 23:59 WIB is in the week, next Monday 00:00 WIB is not', () {
    // Minggu, 13 Des 2026 pukul 23.59 WIB == Minggu, 13 Des 16.59 UTC.
    expect(week.contains(DateTime.utc(2026, 12, 13, 16, 59)), isTrue);
    // Senin, 14 Des 2026 pukul 00.00 WIB == Minggu, 13 Des 17.00 UTC.
    expect(week.contains(DateTime.utc(2026, 12, 13, 17)), isFalse);
  });

  test(
    'WIB is used, not the UTC date: 18.00 UTC on Sunday is Monday in WIB',
    () {
      // Minggu, 6 Des 2026 pukul 18.00 UTC == Senin, 7 Des 01.00 WIB.
      expect(week.contains(DateTime.utc(2026, 12, 6, 18)), isTrue);
      // Senin, 7 Des 2026 pukul 06.59 UTC == Senin, 7 Des 13.59 WIB.
      expect(week.contains(DateTime.utc(2026, 12, 7, 6, 59)), isTrue);
    },
  );

  test('week label spans two months and previous/next weeks are adjacent', () {
    // Senin, 30 Nov 2026.
    final novemberWeek = weekContaining(DateTime.utc(2026, 11, 30, 7));
    expect(novemberWeek.monday, DateTime.utc(2026, 11, 30));
    expect(
      weekLabel(novemberWeek.monday),
      'Senin, 30 Nov – Minggu, 6 Des 2026',
    );
    expect(novemberWeek.previous.monday, DateTime.utc(2026, 11, 23));
    expect(novemberWeek.next, weekContaining(DateTime.utc(2026, 12, 7, 7)));
  });

  test(
    'completed bookings: this week counts, last week and pending do not',
    () {
      final bookings = <Map<String, dynamic>>[
        // Kamis, 10 Des 2026 pukul 09.00 WIB == 02.00 UTC.
        booking(
          id: 'a',
          status: 'completed',
          completedAt: '2026-12-10T02:00:00Z',
        ),
        // Senin, 7 Des 2026 pukul 00.30 WIB == Minggu, 6 Des 17.30 UTC.
        booking(
          id: 'b',
          status: 'completed',
          completedAt: '2026-12-06T17:30:00Z',
        ),
        // Minggu, 13 Des 2026 pukul 23.00 WIB == 16.00 UTC.
        booking(
          id: 'c',
          status: 'completed',
          completedAt: '2026-12-13T16:00:00Z',
        ),
        // Minggu, 6 Des 2026 pukul 10.00 WIB == 03.00 UTC: minggu lalu.
        booking(
          id: 'd',
          status: 'completed',
          completedAt: '2026-12-06T03:00:00Z',
        ),
        // Selesai minggu ini tapi statusnya bukan completed.
        booking(
          id: 'e',
          status: 'confirmed',
          completedAt: '2026-12-10T02:00:00Z',
        ),
        // completed_at kosong: tanggal updated_at minggu ini dipakai.
        booking(
          id: 'f',
          status: 'completed',
          updatedAt: '2026-12-09T05:00:00Z',
        ),
        // Tidak ada tanggal selesai sama sekali: tidak dihitung.
        booking(id: 'g', status: 'completed'),
      ];
      final rows = completedBookingsInWeek(bookings, week);
      expect(rows.map((row) => row['id']).toList(), ['c', 'a', 'f', 'b']);
    },
  );

  test('previous week contains last week bookings and not this week', () {
    final bookings = <Map<String, dynamic>>[
      booking(
        id: 'a',
        status: 'completed',
        completedAt: '2026-12-10T02:00:00Z',
      ),
      booking(
        id: 'd',
        status: 'completed',
        completedAt: '2026-12-06T03:00:00Z',
      ),
      // Senin, 30 Nov 2026 pukul 09.00 WIB == 02.00 UTC.
      booking(
        id: 'h',
        status: 'completed',
        completedAt: '2026-11-30T02:00:00Z',
      ),
    ];
    final lastWeek = week.previous;
    expect(lastWeek.monday, DateTime.utc(2026, 11, 30));
    final rows = completedBookingsInWeek(bookings, lastWeek);
    expect(rows.map((row) => row['id']).toList(), ['d', 'h']);
  });

  test('new partners: created this week counts, earlier does not', () {
    final partners = <Map<String, dynamic>>[
      partner(id: 'p1', createdAt: '2026-12-08T04:00:00Z'),
      partner(id: 'p2', createdAt: '2026-12-05T04:00:00Z'),
      partner(id: 'p3', createdAt: '2026-12-13T16:30:00Z'),
      partner(id: 'p4'),
    ];
    final rows = newPartnersInWeek(partners, week);
    expect(rows.map((row) => row['id']).toList(), ['p3', 'p1']);
  });

  test('complaints: filed this week counts, last week does not', () {
    final complaints = <Map<String, dynamic>>[
      complaint(id: 'k1', createdAt: '2026-12-09T10:00:00Z'),
      complaint(id: 'k2', createdAt: '2026-12-06T10:00:00Z'),
      complaint(id: 'k3', createdAt: '2026-12-07T00:30:00Z'),
    ];
    final rows = complaintsInWeek(complaints, week);
    expect(rows.map((row) => row['id']).toList(), ['k1', 'k3']);
  });

  test('empty input gives zero counts and an empty report', () {
    final data = WeeklyReportData.build(
      week: week,
      bookings: [],
      partners: [],
      complaints: [],
    );
    expect(data.completedCount, 0);
    expect(data.newPartnerCount, 0);
    expect(data.complaintCount, 0);
    expect(data.isEmpty, isTrue);
  });

  test('WeeklyReportData.build counts the three lists for the week', () {
    final data = WeeklyReportData.build(
      week: week,
      bookings: [
        booking(
          id: 'a',
          status: 'completed',
          completedAt: '2026-12-10T02:00:00Z',
        ),
        booking(
          id: 'd',
          status: 'completed',
          completedAt: '2026-12-06T03:00:00Z',
        ),
      ],
      partners: [partner(id: 'p1', createdAt: '2026-12-08T04:00:00Z')],
      complaints: [complaint(id: 'k1', createdAt: '2026-12-09T10:00:00Z')],
    );
    expect(data.completedCount, 1);
    expect(data.newPartnerCount, 1);
    expect(data.complaintCount, 1);
    expect(data.isEmpty, isFalse);
  });
}
