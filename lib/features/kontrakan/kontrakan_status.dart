// SEWAAN — Status order Sewa Kontrakan (logika murni, bisa diuji).
//
// Alur baru (migrasi 0037, keputusan Riki 11 Des 2026 18:34 WIB):
// survei dulu GRATIS tanpa bayar; setelah cocok baru bayar (tunai
// ke admin atau QRIS); uang ditahan SEWAAN sampai serah terima
// kunci lalu diteruskan ke pemilik. Jalur langsung tanpa survei
// tetap ada. Status HANYA berubah lewat kontrakan_transition() di
// database; file ini hanya label + aturan tampil di aplikasi.

/// Label status Bahasa Indonesia untuk order kontrakan.
const kontrakanStatusLabels = <String, String>{
  'menunggu_bayar': 'Menunggu pembayaran',
  'menunggu_konfirmasi': 'Menunggu konfirmasi admin',
  'menunggu_survei': 'Menunggu survei',
  'menunggu_pembayaran': 'Cocok — menunggu pembayaran',
  'terbayar_ditahan': 'Terbayar — ditahan SEWAAN',
  'deal': 'Deal disepakati',
  'survei_tidak_cocok': 'Survei tidak cocok',
  'refund': 'Refund selesai',
  'dana_diteruskan': 'Selesai — dana diteruskan ke pemilik',
  'batal': 'Dibatalkan',
};

String kontrakanStatusLabel(String status) =>
    kontrakanStatusLabels[status] ?? status;

/// Label tampil yang memperhitungkan jadwal survei: survei yang
/// sudah disepakati tampil "Survei dijadwalkan".
String kontrakanDisplayStatusLabel(
  String status, {
  DateTime? surveyAgreedAt,
}) {
  if (status == 'menunggu_survei' && surveyAgreedAt != null) {
    return 'Survei dijadwalkan';
  }
  return kontrakanStatusLabel(status);
}

/// Label pilihan alur penyewa.
const kontrakanFlowLabels = <String, String>{
  'survey': 'Survei dulu (gratis)',
  'direct': 'Bayar langsung',
};

String kontrakanFlowLabel(String flow) =>
    kontrakanFlowLabels[flow] ?? flow;

/// Status akhir: tidak ada lagi aksi untuk order ini.
bool kontrakanIsFinalStatus(String status) => switch (status) {
  'refund' || 'dana_diteruskan' || 'batal' => true,
  _ => false,
};

/// Aksi yang boleh dilakukan PENYEWA pada satu status order.
List<String> kontrakanRenterActions(String status) => switch (status) {
  'menunggu_bayar' => ['bayar', 'batal'],
  'menunggu_survei' => ['cocok', 'survei_tidak_cocok', 'batal'],
  'menunggu_pembayaran' => ['bayar', 'batal'],
  _ => const [],
};

/// Aksi yang boleh dilakukan ADMIN pada satu status order.
List<String> kontrakanAdminActions(String status, String flow) =>
    switch (status) {
      // Klaim QRIS penyewa: verifikasi lalu tandai terbayar.
      'menunggu_konfirmasi' => ['konfirmasi_qris'],
      // Tunai diterima admin langsung (belum ada klaim QRIS).
      'menunggu_bayar' || 'menunggu_pembayaran' => ['konfirmasi_tunai'],
      'survei_tidak_cocok' => ['refund'],
      'terbayar_ditahan' || 'deal' => ['dana_diteruskan', 'refund'],
      _ => const [],
    };

/// Status order kontrakan yang menampilkan tombol chat penyewa <->
/// pemilik (Phase 37, migrasi 0034): sejak pesanan survei dibuat
/// (menunggu_survei, gratis) sampai dana diteruskan — masa
/// koordinasi survei, pembayaran, dan serah terima kunci. Jalur
/// langsung sebelum bayar (menunggu_bayar) belum ada chat supaya
/// koordinasi tetap di dalam alur; status akhir ditangani admin.
const kontrakanChatActiveStatuses = <String>{
  'menunggu_survei',
  'menunggu_pembayaran',
  'menunggu_konfirmasi',
  'terbayar_ditahan',
  'deal',
};

/// true bila tombol chat kontrakan harus tampil untuk [status]
/// (kedua sisi: "Chat Pemilik" untuk penyewa, "Chat Penyewa" untuk
/// pemilik).
bool shouldShowKontrakanChatButton(String status) =>
    kontrakanChatActiveStatuses.contains(status);
