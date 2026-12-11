// SEWAAN — Format tanggal/jam + label metode bayar ramah warga.
//
// Antrean perbaikan kecil Riki 11 Des 2026 20:48 WIB: jadwal tidak
// boleh tampil mentah ISO ("2026-12-12T09:00:00+00:00") dan label
// bayar "cash/qris" menjadi "Tunai/QRIS" di semua layar.

const _hari = [
  'Senin',
  'Selasa',
  'Rabu',
  'Kamis',
  'Jumat',
  'Sabtu',
  'Minggu',
];

const _bulan = [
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

/// Singkatan zona waktu Indonesia dari offset perangkat.
String zonaWaktuIndonesia(Duration offset) {
  final jam = offset.inMinutes / 60;
  if (jam == 7) return 'WIB';
  if (jam == 8) return 'WITA';
  if (jam == 9) return 'WIT';
  final tanda = jam >= 0 ? '+' : '-';
  return 'UTC$tanda${jam.abs().toStringAsFixed(0)}';
}

/// "Sabtu, 12 Des 2026 • 09.00 WIB" (waktu lokal perangkat).
String formatJadwalIndonesia(DateTime waktu) {
  final lokal = waktu.toLocal();
  final jam = lokal.hour.toString().padLeft(2, '0');
  final menit = lokal.minute.toString().padLeft(2, '0');
  return '${_hari[lokal.weekday - 1]}, ${lokal.day} '
      '${_bulan[lokal.month - 1]} ${lokal.year} • $jam.$menit '
      '${zonaWaktuIndonesia(lokal.timeZoneOffset)}';
}

/// Parse string ISO dari database lalu format; gagal parse
/// dikembalikan apa adanya (tidak menyembunyikan data).
String formatJadwalDariIso(String? iso) {
  if (iso == null || iso.isEmpty) return '-';
  final parsed = DateTime.tryParse(iso);
  if (parsed == null) return iso;
  return formatJadwalIndonesia(parsed);
}

/// Label metode bayar untuk pengguna.
String labelMetodeBayar(String? method) => switch (method) {
  'cash' => 'Tunai',
  'qris' => 'QRIS',
  null || '' => '-',
  _ => method,
};
