// SEWAAN — Local notifications (Rp0, tanpa server push).
// Dipakai untuk: pengingat jadwal booking + menampilkan notifikasi
// in-app saat Realtime menerima perubahan status.
// Push jarak jauh (FCM) BELUM AKTIF — lihat Zero Budget Policy §4.
import 'package:flutter_local_notifications/flutter_local_notifications.dart';

class LocalNotifications {
  static final _plugin = FlutterLocalNotificationsPlugin();
  static bool _initialized = false;

  static Future<void> init() async {
    if (_initialized) return;
    const android = AndroidInitializationSettings('@mipmap/ic_launcher');
    const settings = InitializationSettings(android: android);
    await _plugin.initialize(settings);
    _initialized = true;
  }

  static Future<void> showBookingUpdate({
    required String title,
    required String body,
  }) async {
    if (!_initialized) return;
    await _plugin.show(
      DateTime.now().millisecondsSinceEpoch ~/ 1000,
      title,
      body,
      const NotificationDetails(
        android: AndroidNotificationDetails(
          'sewaan_booking',
          'Pembaruan Pesanan',
          channelDescription: 'Status pesanan SEWAAN',
          importance: Importance.high,
          priority: Priority.high,
        ),
      ),
    );
  }

  /// Dijadwalkan saat booking dibuat: pengingat 1 jam sebelum jadwal.
  static Future<void> scheduleReminder({
    required DateTime scheduledAt,
    required String bookingCode,
  }) async {
    if (!_initialized) return;
    final when = scheduledAt.subtract(const Duration(hours: 1));
    if (when.isBefore(DateTime.now())) return;
    // TODO Phase 5: pakai zonedSchedule + paket timezone bila
    // pengingat terjadwal dibutuhkan. Untuk v1, pengingat ditampilkan
    // saat aplikasi dibuka (cek jadwal di beranda).
  }
}
