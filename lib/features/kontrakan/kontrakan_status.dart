// SEWAAN — Status order Sewa Kontrakan (logika murni, bisa diuji).
//
// Alur escrow (migrasi 0022): penyewa bayar dulu via transfer manual,
// SEWAAN menahan dana sampai survei/deal selesai. Status HANYA berubah
// lewat kontrakan_transition() di database; file ini hanya label +
// aturan tampil di aplikasi.

/// Label status Bahasa Indonesia untuk order kontrakan.
const kontrakanStatusLabels = <String, String>{
  'menunggu_bayar': 'Menunggu pembayaran',
  'menunggu_konfirmasi': 'Menunggu konfirmasi admin',
  'menunggu_survei': 'Menunggu hasil survei',
  'deal': 'Deal disepakati',
  'survei_tidak_cocok': 'Survei tidak cocok',
  'refund': 'Refund selesai',
  'dana_diteruskan': 'Dana diteruskan ke pemilik',
  'batal': 'Dibatalkan',
};

String kontrakanStatusLabel(String status) =>
    kontrakanStatusLabels[status] ?? status;

/// Label pilihan alur penyewa.
const kontrakanFlowLabels = <String, String>{
  'survey': 'Survei dulu',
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
  'menunggu_survei' => ['deal', 'survei_tidak_cocok'],
  _ => const [],
};

/// Aksi yang boleh dilakukan ADMIN pada satu status order.
List<String> kontrakanAdminActions(String status, String flow) =>
    switch (status) {
      'menunggu_konfirmasi' => [
        if (flow == 'survey') 'konfirmasi_survei' else 'konfirmasi_deal',
      ],
      'survei_tidak_cocok' => ['refund'],
      'deal' => ['dana_diteruskan'],
      _ => const [],
    };

/// Status order kontrakan yang menampilkan tombol chat penyewa <->
/// pemilik (Phase 37, migrasi 0034): mulai pembayaran diklaim
/// (menunggu_konfirmasi) sampai deal — masa koordinasi survei dan
/// serah terima. Sebelum bayar (menunggu_bayar) belum ada chat,
/// supaya koordinasi tetap di dalam alur escrow; status akhir dan
/// survei_tidak_cocok ditangani admin, bukan chat.
const kontrakanChatActiveStatuses = <String>{
  'menunggu_konfirmasi',
  'menunggu_survei',
  'deal',
};

/// true bila tombol chat kontrakan harus tampil untuk [status]
/// (kedua sisi: "Chat Pemilik" untuk penyewa, "Chat Penyewa" untuk
/// pemilik).
bool shouldShowKontrakanChatButton(String status) =>
    kontrakanChatActiveStatuses.contains(status);
