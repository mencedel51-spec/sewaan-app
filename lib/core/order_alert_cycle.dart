// SEWAAN — Hitung mundur putaran peringatan orderan baru (Phase 31).
//
// Logika murni (tanpa Supabase / plugin), bisa diuji.
//
// Aturan yang DIKUNCI Riki (11 Des 2026, 04:39 WIB):
// - Hitung mundur = durasi SATU putaran bunyi + getar keras
//   (30 detik), BUKAN auto-tolak. Pesanan tetap pending mengikuti
//   SOP 15 menit + aturan backup mitra 15 menit.
// - Tiap putaran baru (peringatan diulang tiap polling 30 detik,
//   maks 10x — lihat partner_notified_orders.dart) hitung mundur
//   mulai lagi dari 30.
// - Hitung mundur yang berdetak tiap detik tinggal di LAYAR
//   "pesanan masuk" (Timer Dart). Notifikasi Android TIDAK bisa
//   berdetak per detik tanpa membunyikan alarm ulang tiap detik
//   (update notifikasi memicu bunyi channel) — jadi notifikasi hanya
//   membawa teks statis "Sisa 30 detik" per putaran, dan layar yang
//   berdetak.

/// Durasi satu putaran bunyi + getar keras, dalam detik.
/// Sama dengan interval polling mitra (30 detik) supaya tiap
/// pengulangan = putaran baru.
const int alertCycleSeconds = 30;

/// Sisa detik dalam putaran yang dimulai [cycleStartedAt], dihitung
/// pada [now]. Dijepit 0..[alertCycleSeconds]: sebelum mulai = penuh,
/// sesudah habis = 0 (bukan negatif).
int remainingInCycle({
  required DateTime cycleStartedAt,
  required DateTime now,
}) {
  final elapsed = now.difference(cycleStartedAt).inSeconds;
  final remaining = alertCycleSeconds - elapsed;
  if (remaining <= 0) return 0;
  if (remaining > alertCycleSeconds) return alertCycleSeconds;
  return remaining;
}

/// Label hitung mundur untuk tampilan, mis. "Sisa 30 detik" /
/// "Sisa 1 detik". ("Detik" tidak berubah untuk singular dalam
/// Bahasa Indonesia.)
String countdownLabel(int remainingSeconds) =>
    'Sisa $remainingSeconds detik';

/// Teks badan notifikasi orderan baru: total + hitung mundur putaran.
/// [totalLabel] sudah diformat rupiah, mis. "Rp75.000".
String newOrderBody({required String totalLabel}) =>
    'Total $totalLabel \u2022 Sisa $alertCycleSeconds detik '
    '\u2014 ketuk untuk melihat pesanan.';

/// Satu putaran peringatan untuk satu pesanan: dipakai notifier untuk
/// memberi tahu layar "pesanan masuk" bahwa putaran baru dimulai
/// (hitung mundur di layar direset ke 30).
class AlertCycleEvent {
  const AlertCycleEvent({required this.bookingId, required this.startedAt});

  final String bookingId;
  final DateTime startedAt;

  @override
  bool operator ==(Object other) =>
      other is AlertCycleEvent &&
      other.bookingId == bookingId &&
      other.startedAt == startedAt;

  @override
  int get hashCode => Object.hash(bookingId, startedAt);
}
