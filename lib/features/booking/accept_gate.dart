// Gate Terima (Phase 17) — logika murni, sama dengan gate di
// transition_booking() migrasi 0023 (dipulihkan di 0026).
//
// Mitra TIDAK boleh menerima pesanan non-tunai (QRIS/transfer) sebelum
// pelanggan mengklaim sudah bayar (payments.transfer_claimed_at terisi,
// dari tombol "Saya Sudah Bayar"). Tunai tidak berubah: bayar di akhir.
//
// Aturan UI: tombol Terima nonaktif + penjelasan bila diblokir. Gate
// di database adalah penegak sesungguhnya; UI hanya cermin — bila
// status klaim tidak bisa dimuat (mis. tidak ada baris pembayaran
// yang tercatat), UI TIDAK memblokir, database tetap menegakkan.

/// True bila tombol Terima harus nonaktif karena pembayaran non-tunai
/// belum diklaim pelanggan.
///
/// [hasPaymentRow] = ada baris payments untuk pesanan ini (bila tidak
/// ada baris sama sekali — pesanan lama — jangan blokir di UI).
bool acceptBlockedByPayment({
  required String? paymentMethod,
  required bool hasPaymentRow,
  required DateTime? transferClaimedAt,
}) =>
    hasPaymentRow &&
    paymentMethod != null &&
    paymentMethod != 'cash' &&
    transferClaimedAt == null;

/// Penjelasan untuk mitra saat Terima diblokir gate pembayaran.
const String acceptBlockedMessage =
    'Menunggu pembayaran pelanggan — pesanan QRIS/transfer hanya bisa '
    'diterima setelah pelanggan menekan "Saya Sudah Bayar". '
    'Pesanan tunai tidak kena aturan ini.';
