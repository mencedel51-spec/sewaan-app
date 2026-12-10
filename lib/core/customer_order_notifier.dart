// Notifikasi pembaruan pesanan untuk pelanggan (versi BIASA).
// Standar saja: TANPA bunyi keras, getar kuat, atau prioritas tinggi.
// Mekanisme lokal Rp0, sama seperti notifikasi mitra: polling
// Supabase setiap 30 detik + local notification, tanpa FCM.
// Batasan jujur: bila aplikasi dimatikan total, tidak ada yang bisa
// membangunkan aplikasi tanpa FCM. Hanya berjalan saat aplikasi
// terbuka / di latar (background).
// Dipicu saat: (1) mitra menerima pesanan, (2) mitra berangkat,
// (3) pesanan selesai. Hanya untuk pesanan milik pelanggan itu
// sendiri: polling memakai myBookingsAsCustomer(), yang memfilter
// bookings.customer_id = id pengguna yang masuk.
// Dipakai oleh: lib/main.dart (init) dan customer_home_page.dart.

import 'package:flutter_local_notifications/flutter_local_notifications.dart';

import 'notification_inbox.dart';

class CustomerOrderUpdate {
  const CustomerOrderUpdate({
    required this.id,
    required this.status,
    required this.code,
    required this.title,
    required this.body,
  });
  final String id;
  final String status;
  final String code;
  final String title;
  final String body;
}

class CustomerOrderNotifier {
  CustomerOrderNotifier._();

  static final CustomerOrderNotifier instance = CustomerOrderNotifier._();

  static const String channelId = 'sewaan_order_updates';
  static const String channelName = 'Pembaruan Pesanan';
  static const String channelDescription =
      'Pembaruan status pesananmu di SEWAAN';

  static const Duration pollInterval = Duration(seconds: 30);
  static const AndroidNotificationChannel channel = AndroidNotificationChannel(
    channelId,
    channelName,
    description: channelDescription,
    importance: Importance.defaultImportance,
    playSound: false,
    enableVibration: false,
  );
  static const AndroidNotificationDetails details = AndroidNotificationDetails(
    channelId,
    channelName,
    channelDescription: channelDescription,
    importance: Importance.defaultImportance,
    priority: Priority.defaultPriority,
    playSound: false,
    enableVibration: false,
    enableLights: false,
  );

  final FlutterLocalNotificationsPlugin _plugin =
      FlutterLocalNotificationsPlugin();

  bool _ready = false;

  Future<void> init() async {
    if (_ready) return;
    const androidInit = AndroidInitializationSettings('@mipmap/ic_launcher');
    const settings = InitializationSettings(android: androidInit);
    await _plugin.initialize(settings);
    final android = _plugin
        .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin
        >();
    await android?.createNotificationChannel(channel);
    await android?.requestNotificationsPermission();
    _ready = true;
  }

  static ({String title, String body})? messageForStatus(
    String status,
    String code,
  ) => switch (status) {
    'accepted' => (
      title: 'Mitra menerima pesananmu',
      body: 'Pesanan $code diterima mitra. Mitra akan menyiapkan layananmu.',
    ),
    'on_the_way' => (
      title: 'Mitra berangkat ke lokasimu',
      body: 'Mitra sedang berangkat ke lokasimu untuk pesanan $code.',
    ),
    'completed' => (
      title: 'Pesananmu selesai',
      body: 'Pesanan $code selesai. Terima kasih sudah memakai SEWAAN.',
    ),
    _ => null,
  };

  static List<CustomerOrderUpdate> detectUpdates({
    required Map<String, String> previousStatuses,
    required Iterable<({String id, String status, String code})> current,
  }) {
    final updates = <CustomerOrderUpdate>[];
    for (final order in current) {
      if (previousStatuses[order.id] == order.status) continue;
      final message = messageForStatus(order.status, order.code);
      if (message == null) continue;
      updates.add(
        CustomerOrderUpdate(
          id: order.id,
          status: order.status,
          code: order.code,
          title: message.title,
          body: message.body,
        ),
      );
    }
    return updates;
  }

  Future<void> showOrderUpdate({
    required String status,
    required String code,
  }) async {
    if (!_ready) return;
    final message = messageForStatus(status, code);
    if (message == null) return;
    await _plugin.show(
      '$status-$code'.hashCode.abs(),
      message.title,
      message.body,
      const NotificationDetails(android: details),
    );
  }

  /// Pengingat penilaian (Phase 20): SATU kali per pesanan, lembut —
  /// kanal yang sama (tanpa bunyi/getar keras). Pemanggil WAJIB sudah
  /// menandai pengingat sebagai terkirim SEBELUM memanggil ini.
  Future<void> showRatingReminder({required String code}) async {
    if (!_ready) return;
    await _plugin.show(
      'rating-reminder-$code'.hashCode.abs(),
      'Boleh minta penilaiannya?',
      'Pesanan $code sudah selesai. Penilaianmu membantu mitra '
      'dipercaya warga Sewan.',
      const NotificationDetails(android: details),
    );
  }

  /// Sampaikan notifikasi dari kotak masuk (Phase 28): ambil baris
  /// notifications yang belum dibaca, tampilkan masing-masing
  /// sebagai notifikasi lokal lewat kanal pelanggan yang lembut
  /// (tanpa bunyi/getar keras — standar pelanggan), lalu tandai
  /// dibaca. Dipanggil dari polling 30 detik Beranda pelanggan.
  /// Gagal memuat / gagal menandai tidak boleh mematikan polling
  /// pesanan.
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
          const NotificationDetails(android: details),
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
