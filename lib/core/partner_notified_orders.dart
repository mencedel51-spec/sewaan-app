import 'package:shared_preferences/shared_preferences.dart';

/// Daftar pesanan yang sudah dinotifikasi ke mitra, PERSISTEN (Phase 18).
///
/// Masalah yang diperbaiki: daftar ini dulu hanya di memori, dan seed
/// saat halaman dibuka menelan semua pesanan pending yang sudah ada —
/// pesanan yang masuk saat aplikasi tutup tidak pernah memicu
/// notifikasi keras. Sekarang ID yang sudah dinotifikasi dicatat di
/// SharedPreferences: tiap polling (TERMASUK polling pertama saat
/// halaman dibuka), pesanan pending yang ID-nya belum pernah
/// dinotifikasi memicu notifikasi keras SEKALI, lalu dicatat. Satu
/// pesanan tidak pernah dinotifikasi dua kali.
///
/// Batasan jujur: ini hanya bekerja saat aplikasi mitra sedang berjalan
/// (foreground/background, polling tiap 30 detik). Bila aplikasi
/// dimatikan total, tanpa FCM tidak ada yang bisa membangunkannya.
class PartnerNotifiedOrderStore {
  static const String key = 'sewaan_notified_order_ids';

  /// Jumlah ID yang disimpan, supaya daftar tidak tumbuh tanpa batas.
  /// 200 jauh di atas pesanan pending yang wajar untuk satu mitra.
  static const int maxKeep = 200;

  /// Muat ID yang sudah dinotifikasi (urut dari yang terlama).
  static Future<List<String>> load() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getStringList(key) ?? const <String>[];
  }

  /// Simpan daftar (sudah digabung + dipangkas oleh [mergeNotifiedIds]).
  static Future<void> save(List<String> ids) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(key, ids);
  }
}

/// Pesanan pending yang BELUM pernah dinotifikasi = yang harus dibunyikan.
Set<String> freshPendingIds({
  required Set<String> pendingIds,
  required Set<String> notifiedIds,
}) => pendingIds.difference(notifiedIds);

/// Gabung ID lama + ID baru (tanpa duplikat), pangkas ke [maxKeep]
/// TERAKHIR supaya daftar tidak tumbuh tanpa batas.
List<String> mergeNotifiedIds({
  required List<String> existing,
  required Iterable<String> fresh,
  int maxKeep = PartnerNotifiedOrderStore.maxKeep,
}) {
  final merged = <String>[...existing];
  for (final id in fresh) {
    if (!merged.contains(id)) merged.add(id);
  }
  if (merged.length <= maxKeep) return merged;
  return merged.sublist(merged.length - maxKeep);
}
