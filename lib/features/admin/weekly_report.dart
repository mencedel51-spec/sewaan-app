// Weekly admin report logic: Monday-Sunday weeks in WIB (UTC+7).
//
// Pure Dart (no Flutter imports) so the week boundaries and the
// filtering can be unit-tested without a widget test. The page in
// admin_weekly_report_page.dart only loads rows and renders them.
//
// Schema decision: no new table or column is needed. Everything is
// aggregated from tables that already exist:
//   * completed orders: bookings.status == 'completed', dated by
//     bookings.completed_at (fallback: updated_at when completed_at
//     is null);
//   * new partners: partner_profiles.created_at;
//   * incoming complaints: complaints.created_at.
// A partner's category is derived through partner_services ->
// services.category_id -> categories.name; partner_profiles has no
// category column of its own.

/// WIB is UTC+7 all year (Indonesia has no daylight saving time).
const Duration wibOffset = Duration(hours: 7);

/// Converts an instant to WIB and drops the time part, so the result
/// is the WIB calendar date at 00:00 (kept in UTC to stay
/// timezone-free: Dart weekday math only needs the date fields).
DateTime wibDate(DateTime instant) {
  final wib = instant.toUtc().add(wibOffset);
  return DateTime.utc(wib.year, wib.month, wib.day);
}

/// A Monday-Sunday week in WIB, identified by its Monday date.
class WeeklyReportWeek {
  const WeeklyReportWeek(this.monday);

  /// The Monday of the week (a WIB date at 00:00, stored in UTC).
  final DateTime monday;

  DateTime get sunday => monday.add(const Duration(days: 6));

  WeeklyReportWeek get previous =>
      WeeklyReportWeek(monday.subtract(const Duration(days: 7)));

  WeeklyReportWeek get next =>
      WeeklyReportWeek(monday.add(const Duration(days: 7)));

  /// True when [instant] falls on a WIB day inside this week.
  bool contains(DateTime instant) {
    final day = wibDate(instant);
    return !day.isBefore(monday) &&
        day.isBefore(monday.add(const Duration(days: 7)));
  }

  @override
  bool operator ==(Object other) =>
      other is WeeklyReportWeek && other.monday == monday;

  @override
  int get hashCode => monday.hashCode;

  @override
  String toString() => 'WeeklyReportWeek(${weekLabel(monday)})';
}

/// The Monday-Sunday WIB week containing [now].
WeeklyReportWeek weekContaining(DateTime now) {
  final today = wibDate(now);
  return WeeklyReportWeek(today.subtract(Duration(days: today.weekday - 1)));
}

const List<String> _indonesianMonths = <String>[
  'Jan',
  'Feb',
  'Mar',
  'Apr',
  'Mei',
  'Jun',
  'Jul',
  'Agu',
  'Sep',
  'Okt',
  'Nov',
  'Des',
];

String _dayMonth(DateTime day) =>
    '${day.day} ${_indonesianMonths[day.month - 1]}';

/// 'Senin, 7 – Minggu, 13 Des 2026' for a week; when the week spans
/// two months the month is repeated for both ends.
String weekLabel(DateTime monday) {
  final sunday = monday.add(const Duration(days: 6));
  if (monday.month == sunday.month) {
    return 'Senin, ${monday.day} – Minggu, ${sunday.day} '
        '${_indonesianMonths[sunday.month - 1]} ${sunday.year}';
  }
  return 'Senin, ${_dayMonth(monday)} – Minggu, ${_dayMonth(sunday)} '
      '${sunday.year}';
}

/// Parses a Supabase timestamp (ISO-8601 string) or a DateTime.
DateTime? parseInstant(dynamic value) {
  if (value is DateTime) return value;
  if (value is String) return DateTime.tryParse(value);
  return null;
}

/// When a booking was completed: completed_at, falling back to
/// updated_at when completed_at was never set.
DateTime? completedInstant(Map<String, dynamic> booking) =>
    parseInstant(booking['completed_at']) ??
    parseInstant(booking['updated_at']);

/// Orders completed inside [week], newest completion first.
List<Map<String, dynamic>> completedBookingsInWeek(
  List<Map<String, dynamic>> bookings,
  WeeklyReportWeek week,
) {
  final rows = bookings.where((booking) {
    if (booking['status'] != 'completed') return false;
    final done = completedInstant(booking);
    return done != null && week.contains(done);
  }).toList();
  rows.sort((a, b) => completedInstant(b)!.compareTo(completedInstant(a)!));
  return rows;
}

/// Partners whose profile was created inside [week], newest first.
List<Map<String, dynamic>> newPartnersInWeek(
  List<Map<String, dynamic>> partners,
  WeeklyReportWeek week,
) {
  final rows = partners.where((partner) {
    final created = parseInstant(partner['created_at']);
    return created != null && week.contains(created);
  }).toList();
  rows.sort(
    (a, b) =>
        parseInstant(b['created_at'])!
            .compareTo(parseInstant(a['created_at'])!),
  );
  return rows;
}

/// Complaints filed inside [week], newest first.
List<Map<String, dynamic>> complaintsInWeek(
  List<Map<String, dynamic>> complaints,
  WeeklyReportWeek week,
) {
  final rows = complaints.where((complaint) {
    final created = parseInstant(complaint['created_at']);
    return created != null && week.contains(created);
  }).toList();
  rows.sort(
    (a, b) =>
        parseInstant(b['created_at'])!
            .compareTo(parseInstant(a['created_at'])!),
  );
  return rows;
}

/// The three filtered lists for one week, built from raw rows.
class WeeklyReportData {
  WeeklyReportData({
    required this.week,
    required this.completedBookings,
    required this.newPartners,
    required this.complaints,
  });

  factory WeeklyReportData.build({
    required WeeklyReportWeek week,
    required List<Map<String, dynamic>> bookings,
    required List<Map<String, dynamic>> partners,
    required List<Map<String, dynamic>> complaints,
  }) {
    return WeeklyReportData(
      week: week,
      completedBookings: completedBookingsInWeek(bookings, week),
      newPartners: newPartnersInWeek(partners, week),
      complaints: complaintsInWeek(complaints, week),
    );
  }

  final WeeklyReportWeek week;
  final List<Map<String, dynamic>> completedBookings;
  final List<Map<String, dynamic>> newPartners;
  final List<Map<String, dynamic>> complaints;

  int get completedCount => completedBookings.length;
  int get newPartnerCount => newPartners.length;
  int get complaintCount => complaints.length;
  bool get isEmpty =>
      completedCount == 0 && newPartnerCount == 0 && complaintCount == 0;
}
