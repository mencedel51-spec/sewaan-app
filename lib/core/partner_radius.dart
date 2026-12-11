// SEWAAN — Radius Layanan Mitra (Phase 34).
//
// Kuncian Riki 9 Des 2026, 08:35 WIB (poin 11): mitra mengatur
// jarak maksimal orderan yang mau diterima (mis. 3 km dari
// rumahnya).
//
// Aturan penyaringan (logika murni, bisa diuji tanpa Supabase):
// - Tanpa radius (null) -> penawaran SELALU tampil.
// - Jarak pelanggan tidak diketahui (tidak ada di peta jarak) ->
//   penawaran tetap tampil — jangan menghukum mitra karena data
//   lokasi yang tidak ada.
// - Jarak <= radius -> tampil; jarak > radius -> sembunyi.
// - Batas (jarak == radius) masih tampil.
// - Daftar asli tidak diubah — fungsi mengembalikan salinan yang
//   sudah disaring + jumlah yang disembunyikan.

import '../data/models/service.dart';

/// Pilihan radius di pengaturan mitra (km). null = tanpa batas.
/// Batas UI 10 km (cukup untuk Sewan + sekitarnya); CHECK database
/// mengizinkan sampai 100 km untuk fleksibilitas nanti.
const List<double?> partnerRadiusOptions = [null, 1, 2, 3, 5, 10];

/// Label satu pilihan radius ("Tanpa batas" / "3 km").
String partnerRadiusLabel(double? radiusKm) =>
    radiusKm == null ? 'Tanpa batas' : '${radiusKm.toStringAsFixed(0)} km';

/// Hasil penyaringan: penawaran yang tampil + jumlah yang
/// disembunyikan karena di luar radius.
({List<PartnerService> visible, int hiddenCount}) filterOffersByRadius(
  List<PartnerService> offers, {
  Map<String, double>? distancesKm,
}) {
  final visible = <PartnerService>[];
  var hidden = 0;
  for (final offer in offers) {
    final radius = offer.partner?.maxServiceRadiusKm;
    final distance = distancesKm?[offer.partnerId];
    if (radius == null || distance == null || distance <= radius) {
      visible.add(offer);
    } else {
      hidden++;
    }
  }
  return (visible: visible, hiddenCount: hidden);
}
