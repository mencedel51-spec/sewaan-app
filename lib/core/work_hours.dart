// SEWAAN — Jam kerja mitra (tugas 5 ronde 15 Des 2026).
//
// Format tersimpan di partner_profiles.work_hours (kolom 0062):
// JSON per hari {"mon":[8,17],...,"sun":null} — [jam mulai, jam
// selesai) waktu lokal Asia/Jakarta, null = libur. Format yang sama
// dibaca booking_conflict_proven() di migrasi 0063 untuk membuktikan
// bentrok "di luar jam kerja". Semua fungsi di sini murni + teruji.
import 'dart:convert';

/// Kunci hari Senin..Minggu (urutan DateTime.weekday 1..7).
const workDayKeys = ['mon', 'tue', 'wed', 'thu', 'fri', 'sat', 'sun'];

const workDayLabels = [
  'Senin',
  'Selasa',
  'Rabu',
  'Kamis',
  'Jumat',
  'Sabtu',
  'Minggu',
];

/// Satu hari kerja: [startHour, endHour) atau null = libur.
typedef WorkDay = ({int start, int end})?;

/// Jam kerja seminggu penuh, indeks 0=Senin .. 6=Minggu.
typedef WorkHours = List<WorkDay>;

/// Default wajar: Senin–Sabtu 08.00–17.00, Minggu libur.
WorkHours defaultWorkHours() => [
  for (var i = 0; i < 6; i++) (start: 8, end: 17),
  null,
];

/// Parse JSON tersimpan; null/rusak -> null (belum diatur).
WorkHours? parseWorkHours(String? raw) {
  if (raw == null || raw.trim().isEmpty) return null;
  try {
    final decoded = jsonDecode(raw);
    if (decoded is! Map) return null;
    final days = <WorkDay>[];
    for (final key in workDayKeys) {
      final slot = decoded[key];
      if (slot == null) {
        days.add(null);
        continue;
      }
      if (slot is! List || slot.length != 2) return null;
      final start = (slot[0] as num?)?.toInt();
      final end = (slot[1] as num?)?.toInt();
      if (start == null || end == null) return null;
      if (start < 0 || end > 24 || start >= end) return null;
      days.add((start: start, end: end));
    }
    return days;
  } catch (_) {
    return null;
  }
}

String encodeWorkHours(WorkHours days) {
  final map = <String, dynamic>{};
  for (var i = 0; i < 7; i++) {
    final day = i < days.length ? days[i] : null;
    map[workDayKeys[i]] = day == null ? null : [day.start, day.end];
  }
  return jsonEncode(map);
}

String _jam(int hour) => '${hour.toString().padLeft(2, '0')}.00';

/// Ringkasan ramah pelanggan, mis.
/// "Senin–Sabtu 08.00–17.00 • Minggu libur".
String workHoursSummary(WorkHours days) {
  final parts = <String>[];
  var i = 0;
  while (i < 7) {
    final day = days[i];
    var j = i;
    while (j + 1 < 7 && days[j + 1] == day) {
      j++;
    }
    final range = i == j
        ? workDayLabels[i]
        : '${workDayLabels[i]}–${workDayLabels[j]}';
    parts.add(
      day == null
          ? '$range libur'
          : '$range ${_jam(day.start)}–${_jam(day.end)}',
    );
    i = j + 1;
  }
  return parts.join(' • ');
}

/// True bila [when] (waktu lokal perangkat) di dalam jam kerja.
/// Belum diatur (null) = selalu di dalam (tidak membuktikan bentrok).
bool isWithinWorkHours(WorkHours? days, DateTime when) {
  if (days == null) return true;
  final day = days[when.weekday - 1];
  if (day == null) return false;
  return when.hour >= day.start && when.hour < day.end;
}

/// Bentrok terbukti sisi klien (cermin booking_conflict_proven 0063):
/// pesanan aktif lain beririsan <2 jam, atau di luar jam kerja.
bool conflictProven({
  required DateTime scheduledAt,
  required Iterable<DateTime> otherActiveSchedules,
  WorkHours? workHours,
}) {
  for (final other in otherActiveSchedules) {
    if (other.difference(scheduledAt).abs() < const Duration(hours: 2)) {
      return true;
    }
  }
  return !isWithinWorkHours(workHours, scheduledAt.toLocal());
}
