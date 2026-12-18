// SEWAAN — Pengingat survei Kontrakan (notifikasi lokal terjadwal).
//
// Perintah Riki 11 Des 2026 17:11 WIB. Saat jadwal survei disepakati,
// HP masing-masing pihak menjadwalkan pengingat 2 jam sebelum survei
// (mode tidak-exact: tanpa izin alarm khusus, cukup untuk pengingat).
//
// Keterbatasan jujur (tanpa FCM): pengingat hanya terjadwal di HP
// yang membuka aplikasi sesudah kesepakatan terlihat/dibuat, dan
// aplikasi yang dimatikan total tidak bisa dibangunkan. Chat
// penyewa-pemilik tetap jalur koordinasi bebasnya.

import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/data/latest.dart' as tz_data;
import 'package:timezone/timezone.dart' as tz;

import 'kontrakan_survey.dart';

class SurveyReminder {
  SurveyReminder._();

  static final SurveyReminder instance = SurveyReminder._();

  static const channelId = 'sewaan_survey_reminder';
  static const channelName = 'Pengingat Survei';
  static const channelDescription =
      'Pengingat jadwal survei kontrakan yang sudah disepakati.';

  final FlutterLocalNotificationsPlugin _plugin =
      FlutterLocalNotificationsPlugin();
  bool _ready = false;

  /// ID notifikasi deterministik per pesanan kontrakan (masker 31 bit
  /// seperti notificationIdForBooking, di-XOR konstanta supaya tidak
  /// bertabrakan dengan peringatan orderan jasa).
  static int notificationIdForOrder(String orderId) {
    final hex = orderId.replaceAll('-', '');
    int? parsed;
    if (hex.length >= 8) {
      parsed = int.tryParse(hex.substring(0, 8), radix: 16);
    }
    final masked = ((parsed ?? orderId.hashCode) ^ 0x5E17A000) & 0x7FFFFFFF;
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

  /// Jadwalkan (atau jadwalkan ulang) pengingat untuk [orderId] pada
  /// jadwal survei yang disepakati. Bila waktu pengingat sudah lewat,
  /// pengingat lama dibatalkan dan tidak ada yang baru. Kegagalan
  /// tidak pernah menggagalkan alur pesanan (ditelan diam-diam —
  /// pengingat adalah pembantu, bukan syarat).
  Future<void> scheduleForAgreedSurvey({
    required String orderId,
    required String orderCode,
    required DateTime agreedAt,
  }) async {
    try {
      await _init();
      final id = notificationIdForOrder(orderId);
      await _plugin.cancel(id);
      final reminderAt = surveyReminderTime(agreedAt, DateTime.now());
      if (reminderAt == null) return;
      final jakarta = tz.getLocation('Asia/Jakarta');
      final scheduled = tz.TZDateTime.from(reminderAt, jakarta);
      await _plugin.zonedSchedule(
        id,
        'Pengingat survei kontrakan',
        'Survei pesanan $orderCode hari ini jam '
            '${agreedAt.toLocal().hour.toString().padLeft(2, '0')}.'
            '${agreedAt.toLocal().minute.toString().padLeft(2, '0')} '
            '(2 jam lagi). Sepakati titik temunya lewat chat.',
        scheduled,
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
      // Pengingat gagal terjadwal tidak boleh mengganggu pesanan.
    }
  }

  /// Batalkan pengingat pesanan ini (jadwal berubah / tidak sepakat).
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
