// SEWAAN — Izin notifikasi sistem Android (Phase 36).
//
// Temuan uji live 11 Des 2026: kartu "Notifikasi keras: aktif" di
// Beranda Mitra HANYA memeriksa izin DND — bukan izin notifikasi
// Android 13+. Bila izin notifikasi ditolak di Pengaturan sistem,
// `FlutterLocalNotificationsPlugin.show()` diam-diam tidak
// menampilkan apa-apa, sementara kartu tetap mengklaim "aktif".
// Sejak Phase 36, status izin notifikasi diperiksa jujur dan
// ditampilkan terpisah dari status DND.
//
// Membuka halaman Pengaturan butuh kode native (MethodChannel ini);
// memeriksa izin memakai API plugin (lihat
// PartnerOrderNotifier.areNotificationsEnabled).
// Semua pemanggilan native dibungkus aman (pola yang sama dengan
// DndAccess / StrongVibration): gagal = false / tidak ada aksi,
// tidak pernah melempar ke pemanggil.
import 'package:flutter/services.dart';

class NotificationPermission {
  NotificationPermission._();

  static const MethodChannel _channel =
      MethodChannel('sewaan/notification_settings');

  /// Buka halaman Pengaturan "Notifikasi" untuk aplikasi ini
  /// (deep-link paket; fallback ke halaman detail aplikasi bila
  /// perangkat tidak mendukungnya).
  static Future<void> openSettings() async {
    try {
      await _channel.invokeMethod<void>('openNotificationSettings');
    } on PlatformException {
      // Tidak ada yang bisa dilakukan dari sini.
    } on MissingPluginException {
      // Sama seperti di atas (mis. di test widget tanpa native).
    }
  }
}
