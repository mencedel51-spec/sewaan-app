import 'dart:typed_data';

import 'package:flutter_local_notifications/flutter_local_notifications.dart';

/// Notifikasi lokal yang kuat untuk mitra saat ada orderan baru.
///
/// Bunyi + getar + prioritas tinggi, supaya orderan sulit terlewat.
/// Rp0, tanpa FCM.
///
/// Batasan jujur: notifikasi ini hanya bisa muncul saat aplikasi mitra
/// sedang berjalan (foreground atau background). Bila aplikasi sudah
/// dimatikan total, tanpa FCM tidak ada yang bisa membangunkannya.
///
/// Phase 18b (11 Des 2026): channel DIPINDAH ke `sewaan_new_order_v2`.
/// Alasan — uji live Riki 11 Des 01:53 WIB: notifikasi orderan baru
/// MUNCUL di notification shade tapi TANPA suara dan TANPA getar,
/// padahal kode lama sudah meminta Importance.max + playSound +
/// enableVibration. Di Android, pengaturan channel yang SUDAH dibuat
/// di HP TIDAK berubah walau kode diubah — channel lama bisa saja
/// dalam keadaan bisu di HP itu (pernah dibisukan, atau dibuat saat
/// kondisi tertentu). Channel baru = channel segar dengan pengaturan
/// yang benar; channel lama dihapus supaya tidak membingungkan.
/// Pola getar kini eksplisit (bukan hanya "default") supaya tidak
/// bergantung pada pola default sistem.
class PartnerOrderNotifier {
  PartnerOrderNotifier._();

  static final PartnerOrderNotifier instance = PartnerOrderNotifier._();

  /// Channel AKTIF untuk orderan baru mitra.
  static const String channelId = 'sewaan_new_order_v2';

  /// Channel LAMA (Phase 18 dan sebelumnya). Tidak lagi dipakai;
  /// dihapus saat init supaya tidak tertinggal di pengaturan sistem.
  static const String legacyChannelId = 'sewaan_new_order';

  static const String channelName = 'Orderan baru';
  static const String channelDescription =
      'Notifikasi orderan baru untuk mitra';

  /// Pola getar eksplisit: langsung getar 500ms, jeda 200ms, getar
  /// 500ms, jeda 200ms, getar 500ms. Lebih keras didengar/dirasakan
  /// daripada mengandalkan pola default sistem. (Int64List, bukan
  /// List<int> — itu tipe yang diminta plugin notifikasi.)
  static final Int64List vibrationPattern =
      Int64List.fromList(const [0, 500, 200, 500, 200, 500]);

  static final AndroidNotificationChannel channel =
      AndroidNotificationChannel(
        channelId,
        channelName,
        description: channelDescription,
        importance: Importance.max,
        playSound: true,
        enableVibration: true,
        vibrationPattern: vibrationPattern,
      );

  static final AndroidNotificationDetails newOrderDetails =
      AndroidNotificationDetails(
        channelId,
        channelName,
        channelDescription: channelDescription,
        importance: Importance.max,
        priority: Priority.high,
        playSound: true,
        enableVibration: true,
        vibrationPattern: vibrationPattern,
        enableLights: true,
      );

  final FlutterLocalNotificationsPlugin _plugin =
      FlutterLocalNotificationsPlugin();
  bool _ready = false;

  Future<void> init() async {
    const androidInit = AndroidInitializationSettings('@mipmap/ic_launcher');
    const settings = InitializationSettings(android: androidInit);
    await _plugin.initialize(settings);
    final android = _plugin
        .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin
        >();
    // Hapus channel lama (mungkin bisu di HP ini), lalu buat channel
    // baru yang segar dengan suara + getar + importance max.
    await android?.deleteNotificationChannel(legacyChannelId);
    await android?.createNotificationChannel(channel);
    await android?.requestNotificationsPermission();
    _ready = true;
  }

  /// Tampilkan notifikasi orderan baru. [totalLabel] sudah diformat
  /// rupiah, mis. "Rp150.000".
  Future<void> showNewOrder({
    required String code,
    required String totalLabel,
  }) async {
    if (!_ready) return;
    await _plugin.show(
      code.hashCode.abs(),
      'Orderan baru: $code',
      'Total $totalLabel \u2014 ketuk untuk melihat pesanan.',
      NotificationDetails(android: newOrderDetails),
    );
  }
}
