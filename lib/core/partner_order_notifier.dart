import 'package:flutter_local_notifications/flutter_local_notifications.dart';

/// Notifikasi lokal yang kuat untuk mitra saat ada orderan baru.
///
/// Bunyi + getar + prioritas tinggi, supaya orderan sulit terlewat.
/// Rp0, tanpa FCM.
///
/// Batasan jujur: notifikasi ini hanya bisa muncul saat aplikasi mitra
/// sedang berjalan (foreground atau background). Bila aplikasi sudah
/// dimatikan total, tanpa FCM tidak ada yang bisa membangunkannya.
class PartnerOrderNotifier {
  PartnerOrderNotifier._();

  static final PartnerOrderNotifier instance = PartnerOrderNotifier._();

  final FlutterLocalNotificationsPlugin _plugin =
      FlutterLocalNotificationsPlugin();
  bool _ready = false;

  Future<void> init() async {
    const androidInit = AndroidInitializationSettings('@mipmap/ic_launcher');
    const settings = InitializationSettings(android: androidInit);
    await _plugin.initialize(settings);
    const channel = AndroidNotificationChannel(
      'sewaan_new_order',
      'Orderan baru',
      description: 'Notifikasi orderan baru untuk mitra',
      importance: Importance.max,
      playSound: true,
      enableVibration: true,
    );
    final android = _plugin
        .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin
        >();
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
    const details = AndroidNotificationDetails(
      'sewaan_new_order',
      'Orderan baru',
      channelDescription: 'Notifikasi orderan baru untuk mitra',
      importance: Importance.max,
      priority: Priority.high,
      playSound: true,
      enableVibration: true,
      enableLights: true,
    );
    await _plugin.show(
      code.hashCode.abs(),
      'Orderan baru: $code',
      'Total $totalLabel \u2014 ketuk untuk melihat pesanan.',
      const NotificationDetails(android: details),
    );
  }
}
