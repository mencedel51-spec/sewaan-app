import 'dart:typed_data';

import 'package:flutter_local_notifications/flutter_local_notifications.dart';

import 'dnd_access.dart';
import 'notification_inbox.dart';

/// Notifikasi lokal yang kuat untuk mitra saat ada orderan baru.
///
/// Bunyi + getar + prioritas tinggi, supaya orderan sulit terlewat.
/// Rp0, tanpa FCM.
///
/// Batasan jujur: notifikasi ini hanya bisa muncul saat aplikasi mitra
/// sedang berjalan (foreground atau background). Bila aplikasi sudah
/// dimatikan total, tanpa FCM tidak ada yang bisa membangunkannya.
///
/// Phase 26 (11 Des 2026): channel DIPINDAH ke `sewaan_new_order_v3`
/// + suara lewat jalur ALARM + bypass DND.
/// Alasan — Riki minta notifikasi keras tetap bunyi + getar walau HP
/// mode senyap/DND (penting untuk peluncuran: mitra yang HP-nya
/// senyap tidak boleh kehilangan orderan). Dua lapis:
///  1. `audioAttributesUsage: AudioAttributesUsage.alarm` di channel
///     DAN detail: suara lewat STREAM_ALARM. Volume alarm terpisah
///     dari volume dering — mode senyap biasa tidak membisukannya —
///     dan alarm selalu lolos DND.
///  2. Channel diatur `setBypassDnd(true)` lewat DndAccess
///     (MethodChannel ke MainActivity). Hanya efektif bila mitra
///     memberi izin "Akses Jangan Ganggu" di Pengaturan sistem;
///     tanpa izin, Android mengabaikannya dan status di Beranda
///     mitra menampilkan "belum diizinkan" dengan jujur.
/// Channel baru lagi karena pengaturan channel yang SUDAH dibuat di
/// HP tidak berubah walau kode diubah (pelajaran Phase 18b).
class PartnerOrderNotifier {
  PartnerOrderNotifier._();

  static final PartnerOrderNotifier instance = PartnerOrderNotifier._();

  /// Channel AKTIF untuk orderan baru mitra.
  static const String channelId = 'sewaan_new_order_v3';

  /// Channel LAMA (Phase 18b dan sebelumnya). Tidak lagi dipakai;
  /// dihapus saat init supaya tidak tertinggal di pengaturan sistem.
  static const List<String> legacyChannelIds = [
    'sewaan_new_order',
    'sewaan_new_order_v2',
  ];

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
        audioAttributesUsage: AudioAttributesUsage.alarm,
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
        audioAttributesUsage: AudioAttributesUsage.alarm,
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
    for (final legacy in legacyChannelIds) {
      await android?.deleteNotificationChannel(legacy);
    }
    await android?.createNotificationChannel(channel);
    // Lapis 2 (Phase 26): minta channel menembus DND. Hanya efektif
    // bila mitra memberi izin "Akses Jangan Ganggu"; tanpa izin,
    // panggilan ini tidak berpengaruh (hasilnya diabaikan — status
    // jujur ditampilkan di Beranda mitra).
    await DndAccess.applyBypassDnd(channelId);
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

  /// Sampaikan notifikasi dari kotak masuk (Phase 28): ambil baris
  /// notifications yang belum dibaca, tampilkan masing-masing
  /// sebagai notifikasi lokal lewat channel v3 (bunyi jalur alarm +
  /// getar — mengikuti aturan notifikasi keras), lalu tandai dibaca.
  /// Dipanggil dari polling 30 detik Beranda mitra. Gagal memuat /
  /// gagal menandai tidak boleh mematikan polling pesanan.
  Future<void> deliverUnreadInbox() async {
    if (!_ready) return;
    List<Map<String, dynamic>> unread;
    try {
      unread = await fetchUnreadNotifications();
    } catch (_) {
      return;
    }
    for (final row in unread) {
      final message = inboxMessageFor(row);
      try {
        await _plugin.show(
          (row['id'] as String? ?? message.title).hashCode.abs(),
          message.title,
          message.body,
          NotificationDetails(android: newOrderDetails),
        );
      } catch (_) {
        continue;
      }
      try {
        await markNotificationsRead([row['id'] as String]);
      } catch (_) {
        // Sudah tampil; akan ditandai di polling berikutnya.
      }
    }
  }
}
