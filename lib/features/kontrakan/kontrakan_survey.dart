// SEWAAN — Penjadwalan survei Kontrakan (logika murni, bisa diuji).
//
// Perintah Riki 11 Des 2026 17:11 WIB. Penyewa mengusulkan
// tanggal+jam survei, pemilik menyetujui atau mengusulkan lain,
// bolak-balik sampai sepakat. Database (migrasi 0035, RPC
// kontrakan_survey_schedule) menegakkan aturan yang sama; file ini
// hanya keadaan tampilan + validasi pilihan di aplikasi.

/// Keadaan jadwal survei satu pesanan.
enum SurveyScheduleState {
  /// Belum ada usulan.
  none,

  /// Ada usulan dari saya, menunggu pihak lain.
  waitingOther,

  /// Ada usulan dari pihak lain, menunggu saya (setujui / usulkan lain).
  waitingMe,

  /// Sudah disepakati kedua pihak.
  agreed,
}

/// Turunkan keadaan dari kolom pesanan + id pengguna yang login.
SurveyScheduleState surveyScheduleState({
  required DateTime? proposedAt,
  required String? proposedBy,
  required DateTime? agreedAt,
  required String? myUserId,
}) {
  if (agreedAt != null) return SurveyScheduleState.agreed;
  if (proposedAt == null) return SurveyScheduleState.none;
  return proposedBy != null && proposedBy == myUserId
      ? SurveyScheduleState.waitingOther
      : SurveyScheduleState.waitingMe;
}

/// Status pesanan yang masih boleh mengubah jadwal survei (sama
/// dengan validasi RPC 0035).
const surveyScheduleEditableStatuses = <String>{
  'menunggu_bayar',
  'menunggu_konfirmasi',
  'menunggu_survei',
};

bool canEditSurveySchedule({required String flow, required String status}) =>
    flow == 'survey' && surveyScheduleEditableStatuses.contains(status);

/// Jam survei yang masuk akal: 08.00–17.00 (tepat jam, pilihan chip).
const surveyHourChoices = <int>[8, 9, 10, 11, 12, 13, 14, 15, 16, 17];

/// Tanggal survei paling cepat (besok) dan paling lambat (+14 hari),
/// dihitung dari tanggal lokal [now].
({DateTime first, DateTime last}) surveyDateWindow(DateTime now) {
  final today = DateTime(now.year, now.month, now.day);
  return (
    first: today.add(const Duration(days: 1)),
    last: today.add(const Duration(days: 14)),
  );
}

/// Validasi pilihan jadwal di aplikasi (cermin RPC): besok s.d.
/// +14 hari, jam 08.00–17.00. Mengembalikan pesan kesalahan atau null.
String? validateSurveyChoice(DateTime choice, DateTime now) {
  final window = surveyDateWindow(now);
  final day = DateTime(choice.year, choice.month, choice.day);
  if (day.isBefore(window.first)) return 'Survei paling cepat besok.';
  if (day.isAfter(window.last)) {
    return 'Survei paling lambat 14 hari ke depan.';
  }
  if (choice.hour < 8 || choice.hour > 17 ||
      (choice.hour == 17 && choice.minute > 0)) {
    return 'Jam survei antara 08.00 sampai 17.00.';
  }
  return null;
}

const _dayNames = <String>[
  'Senin',
  'Selasa',
  'Rabu',
  'Kamis',
  'Jumat',
  'Sabtu',
  'Minggu',
];
const _monthNames = <String>[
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

/// Label jadwal Bahasa Indonesia, mis. "Sabtu, 13 Des 2026 • 10.00".
String surveyScheduleLabel(DateTime at) {
  final local = at.toLocal();
  final day = _dayNames[local.weekday - 1];
  final month = _monthNames[local.month - 1];
  final hour = local.hour.toString().padLeft(2, '0');
  final minute = local.minute.toString().padLeft(2, '0');
  return '$day, ${local.day} $month ${local.year} • $hour.$minute';
}

/// Waktu pengingat: 2 jam sebelum survei. null bila sudah lewat
/// (tidak perlu dijadwalkan).
DateTime? surveyReminderTime(DateTime agreedAt, DateTime now) {
  final at = agreedAt.subtract(const Duration(hours: 2));
  return at.isAfter(now) ? at : null;
}
