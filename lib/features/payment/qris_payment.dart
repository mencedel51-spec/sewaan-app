// SEWAAN — Logika murni pembayaran QRIS Shopee (tanpa Supabase, bisa diuji).
//
// Pembayaran online SEWAAN (DIKUNCI Riki 10 Des 2026 08:58 WIB):
// Tunai + QRIS Shopee. Merchant "SEWAAN - HOME SERVICE", QR statis.
// Transfer bank manual dihapus dari checkout (alur klaim/konfirmasi admin
// untuk pesanan lama tetap dipertahankan).

/// Nama merchant QRIS Shopee.
const String qrisMerchantName = 'SEWAAN - HOME SERVICE';

/// Gateway yang dicatat pada baris payments QRIS (lihat migrasi 0020).
const String qrisGateway = 'shopee';

/// Aset gambar kode QR merchant yang dibundel di aplikasi (QR statis,
/// dipotong dari poster asli Riki 10 Des 2026; hasil potong terverifikasi
/// decode ulang ke payload yang sama persis dengan poster). Dipakai bila
/// URL dari platform_settings belum dipasang admin — jadi halaman QRIS
/// selalu menampilkan QR ASLI, tanpa perlu langkah admin dan tanpa
/// bergantung pada jaringan untuk memuat gambarnya.
const String qrisQrAsset = 'assets/qris/qris-sewaan-home-service.jpg';

/// Kunci platform_settings yang menyimpan URL gambar kode QR merchant.
/// Dipakai sebagai OVERRIDE bila admin suatu hari mengganti gambar QR
/// (mis. QR merchant baru). Kosong = pakai aset bundel di atas.
/// TIDAK ADA kode QR palsu.
const String qrisQrUrlSettingKey = 'qris_shopee_qr_url';

/// Metode pembayaran yang ditawarkan di checkout (Tunai + QRIS saja).
const List<String> checkoutPaymentMethods = <String>['cash', 'qris'];

/// True bila [method] ditawarkan di checkout.
bool isCheckoutPaymentMethod(String method) =>
    checkoutPaymentMethods.contains(method);

/// Kunci idempotensi baris payments QRIS untuk satu pesanan.
String qrisIdempotencyKey(String bookingId) => '$bookingId:qris:1';

/// Normalisasi URL kode QR dari platform_settings: null bila kosong.
/// URL kosong/whitespace berarti pakai aset QR bundel (qrisQrAsset).
String? resolveQrisQrUrl(String? raw) {
  final trimmed = raw?.trim() ?? '';
  if (trimmed.isEmpty) return null;
  return trimmed;
}

/// Keadaan baris pembayaran saat halaman QRIS dibuka.
enum QrisPaymentState {
  /// Belum ada baris pembayaran apa pun: halaman boleh membuat baris QRIS.
  needsCreation,

  /// Sudah ada baris QRIS untuk pesanan ini: pakai baris itu.
  existingQris,

  /// Pesanan ini sudah punya baris pembayaran metode lain (mis. tunai):
  /// metode tidak bisa diganti di v1.
  otherMethodChosen,
}

/// Tentukan keadaan halaman QRIS dari baris pembayaran yang sudah ada.
QrisPaymentState resolveQrisPaymentState({
  required bool hasQrisPayment,
  required bool hasOtherPayment,
}) {
  if (hasQrisPayment) return QrisPaymentState.existingQris;
  if (hasOtherPayment) return QrisPaymentState.otherMethodChosen;
  return QrisPaymentState.needsCreation;
}
