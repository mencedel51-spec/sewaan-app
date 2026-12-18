// SEWAAN — Pengingat tenggat biaya layanan pemilik kontrakan
// (notifikasi lokal terjadwal, migrasi 0039).
//
// Keputusan Riki 11 Des 2026 19:06 WIB: tenggat 3 hari selama
// perintisan (bisa diatur admin). HP pemilik menjadwalkan
// pengingat 1 hari sebelum tenggat saat pesanan selesai terlihat
// di aplikasi. Keterbatasan sama seperti pengingat survei: tanpa
// FCM, aplikasi mati total tidak bisa dibangunkan.
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/data/latest.dart' as tz_data;
import 'package:timezone/timezone.dart' as tz;

import '../../core/money.dart';
import 'kontrakan_status.dart';

class FeeReminder {
  FeeReminder._();

  static final FeeReminder instance = FeeReminder._();

  static const channelId = 'sewaan_fee_reminder';
  static const channelName = 'Pengingat Biaya Layanan';
  static const channelDescription =
      'Pengingat tenggat biaya layanan pemilik kontrakan.';

  final FlutterLocalNotificationsPlugin _plugin =
      FlutterLocalNotificationsPlugin();
  bool _ready = false;

  /// ID deterministik per pesanan, XOR konstanta berbeda dari
  /// pengingat survei supaya tidak bertabrakan.
  static int notificationIdForOrder(String orderId) {
    final hex = orderId.replaceAll('-', '');
    int? parsed;
    if (hex.length >= 8) {
      parsed = int.tryParse(hex.substring(0, 8), radix: 16);
    }
    final masked = ((parsed ?? orderId.hashCode) ^ 0x5E17B000) & 0x7FFFFFFF;
    return masked == 0 ? 1 : masked;
  }

  Future<void> _init() async {
    if (_ready) return;
    tz_data.initializeTimeZones();
    const androidInit = AndroidInitializationSettings('@mipmap/ic_launcher');
    const settings = InitializationSettings(android: androidInit);
    await _plugin.initialize(settings);
    final android = _plugin
        .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin
        >();
    await android?.createNotificationChannel(
      const AndroidNotificationChannel(
        channelId,
        channelName,
        description: channelDescription,
        importance: Importance.high,
        playSound: true,
        enableVibration: true,
      ),
    );
    await android?.requestNotificationsPermission();
    _ready = true;
  }

  /// Jadwalkan pengingat 1 hari sebelum [deadline]. Kegagalan
  /// tidak pernah mengganggu alur pesanan.
  Future<void> scheduleForFeeDeadline({
    required String orderId,
    required String orderCode,
    required int serviceFee,
    required DateTime deadline,
  }) async {
    try {
      await _init();
      final id = notificationIdForOrder(orderId);
      await _plugin.cancel(id);
      final reminderAt = kontrakanFeeReminderTime(
        deadline,
        DateTime.now(),
      );
      if (reminderAt == null) return;
      final jakarta = tz.getLocation('Asia/Jakarta');
      await _plugin.zonedSchedule(
        id,
        'Pengingat biaya layanan kontrakan',
        'Biaya layanan ${formatRupiah(serviceFee)} untuk pesanan '
            '$orderCode jatuh tempo besok. Bayar ke admin SEWAAN '
            'supaya listing Anda tidak dibekukan.',
        tz.TZDateTime.from(reminderAt, jakarta),
        const NotificationDetails(
          android: AndroidNotificationDetails(
            channelId,
            channelName,
            channelDescription: channelDescription,
            importance: Importance.high,
            priority: Priority.high,
          ),
        ),
        androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
        uiLocalNotificationDateInterpretation:
            UILocalNotificationDateInterpretation.absoluteTime,
      );
    } catch (_) {
      // Pengingat lokal best-effort: gagal jadwal/batal tidak
      // boleh mengganggu alur pesanan.
    }
  }

  Future<void> cancelForOrder(String orderId) async {
    try {
      await _init();
      await _plugin.cancel(notificationIdForOrder(orderId));
    } catch (_) {
      // Pengingat lokal best-effort: gagal jadwal/batal tidak
      // boleh mengganggu alur pesanan.
    }
  }
}
