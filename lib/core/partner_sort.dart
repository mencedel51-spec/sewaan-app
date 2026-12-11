// SEWAAN — Urutkan Mitra (Phase 33).
//
// Kuncian Riki 9 Des 2026, 08:35 WIB (poin 10): di daftar mitra,
// pelanggan bisa mengurutkan: Termurah / Terdekat / Rating Tertinggi.
//
// Logika murni (bisa diuji tanpa Supabase):
// - Termurah: harga penawaran mitra naik. Ini juga urutan DEFAULT —
//   sama dengan urutan database selama ini (order by price), jadi
//   pelanggan yang tidak menyentuh kontrol tidak merasakan perubahan.
// - Rating Tertinggi: rating rata-rata turun; seri -> jumlah ulasan
//   turun; seri lagi -> harga naik. Mitra tanpa rating (0) jatuh
//   paling bawah dengan sendirinya.
// - Terdekat: jarak (km) dari RPC nearest_partners naik; seri ->
//   harga naik. Mitra yang jaraknya TIDAK diketahui (tidak ada di
//   hasil RPC — mis. belum mengatur lokasi layanan) ditaruh paling
//   bawah, BUKAN ditebak jaraknya.
// - Daftar asli tidak diubah — fungsi mengembalikan salinan yang
//   sudah diurutkan.

import '../data/models/service.dart';

enum PartnerSort { cheapest, nearest, topRated }

extension PartnerSortLabel on PartnerSort {
  String get label => switch (this) {
        PartnerSort.cheapest => 'Termurah',
        PartnerSort.nearest => 'Terdekat',
        PartnerSort.topRated => 'Rating Tertinggi',
      };
}

/// Urutkan salinan [offers] menurut [sort].
///
/// [distancesKm] memetakan id profil mitra -> jarak dari pelanggan
/// (km, dari RPC `nearest_partners`); hanya dipakai untuk Terdekat.
List<PartnerService> sortPartnerOffers(
  List<PartnerService> offers,
  PartnerSort sort, {
  Map<String, double>? distancesKm,
}) {
  final sorted = List<PartnerService>.of(offers);
  switch (sort) {
    case PartnerSort.cheapest:
      sorted.sort((a, b) => a.price.compareTo(b.price));
    case PartnerSort.topRated:
      sorted.sort((a, b) {
        final rating = (b.partner?.ratingAvg ?? 0)
            .compareTo(a.partner?.ratingAvg ?? 0);
        if (rating != 0) return rating;
        final count = (b.partner?.ratingCount ?? 0)
            .compareTo(a.partner?.ratingCount ?? 0);
        if (count != 0) return count;
        return a.price.compareTo(b.price);
      });
    case PartnerSort.nearest:
      sorted.sort((a, b) {
        final da = distancesKm?[a.partnerId];
        final db = distancesKm?[b.partnerId];
        // Jarak tidak diketahui -> paling bawah (bukan ditebak).
        if (da == null && db == null) return a.price.compareTo(b.price);
        if (da == null) return 1;
        if (db == null) return -1;
        final byDistance = da.compareTo(db);
        if (byDistance != 0) return byDistance;
        return a.price.compareTo(b.price);
      });
  }
  return sorted;
}

/// Label jarak dari pelanggan, format Indonesia ("±800 m" / "±1,2 km").
/// Nilai ini PERKIRAAN (jarak dari lokasi layanan mitra, bukan live).
String formatDistanceKm(double km) {
  if (km < 1) {
    final meters = (km * 1000).round();
    return '±$meters m';
  }
  return '±${km.toStringAsFixed(1).replaceAll('.', ',')} km';
}
