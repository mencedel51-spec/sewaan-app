/// Foto depan rumah (Phase 21, antrean lama item 3).
///
/// Pelanggan boleh melampirkan SATU foto tampak depan rumah saat
/// checkout (opsional). Foto diunggah ke bucket publik
/// `booking_house_photos` (migrasi 0025) di folder pengguna sendiri,
/// dan URL-nya tersimpan di bookings.house_photo_url. Mitra pemilik
/// pesanan melihat foto di detail pesanan.
///
/// Foto hanya bisa ditemukan lewat baris bookings yang dilindungi RLS
/// (pemilik pesanan + admin); nama file memakai timestamp sehingga
/// URL tidak bisa ditebak. Bucket ini publik-baca seperti
/// kontrakan_photos — bukan bucket privat.

/// Nama bucket foto depan rumah.
const String housePhotoBucket = 'booking_house_photos';

/// Ekstensi aman dari path file (hanya jpg/jpeg/png/webp, default jpg).
String safeHousePhotoExtension(String filePath) {
  final ext = filePath.split('.').last.toLowerCase();
  return ['jpg', 'jpeg', 'png', 'webp'].contains(ext) ? ext : 'jpg';
}

/// Path Storage: `<uid>/<timestampMs>.<ext>`.
String housePhotoPath({
  required String userId,
  required int timestampMs,
  required String ext,
}) => '$userId/$timestampMs.$ext';
