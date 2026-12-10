// SEWAAN — Akses "Jangan Ganggu" (DND) untuk notifikasi keras mitra
// (Phase 26).
//
// Android TIDAK mengizinkan aplikasi apa pun memaksa bunyi menembus
// mode senyap tanpa izin pengguna. Izin "Akses Jangan Ganggu" harus
// diberikan mitra sendiri di Pengaturan sistem
// (ACTION_NOTIFICATION_POLICY_ACCESS_SETTINGS). Tanpa izin itu,
// notifikasi tetap mengikuti aturan senyap biasa — aplikasi tidak
// boleh mengklaim sebaliknya.
//
// Dua lapis notifikasi keras (lihat partner_order_notifier.dart):
//  1. Suara lewat jalur ALARM (volume alarm terpisah dari volume
//     dering; mode senyap biasa tidak membisukannya; alarm selalu
//     lolos DND).
//  2. Channel diatur bypassDnd lewat kode native (MethodChannel
//     ini) — hanya efektif bila izin DND diberikan; tanpa izin,
//     panggilan native tidak berpengaruh dan status tetap "belum
//     diizinkan".
//
// Semua pemanggilan native dibungkus aman: bila channel tidak ada
// (mis. di test widget tanpa native), hasilnya false — tidak pernah
// melempar ke pemanggil.
import 'package:flutter/services.dart';

class DndAccess {
  DndAccess._();

  static const MethodChannel _channel =
      MethodChannel('sewaan/dnd_access');

  /// Kunci SharedPreferences: panduan satu kali sudah ditampilkan
  /// (ditutup dengan "Nanti saja" atau mitra mengetuk "Buka
  /// Pengaturan"). Statusnya sendiri TETAP ditampilkan jujur di
  /// Beranda mitra walau panduan sudah tidak muncul lagi.
  static const String guideShownKey = 'sewaan_dnd_guide_shown';

  /// Apakah mitra sudah memberi izin "Akses Jangan Ganggu".
  static Future<bool> isGranted() async {
    try {
      final granted =
          await _channel.invokeMethod<bool>('isDndAccessGranted');
      return granted ?? false;
    } on PlatformException {
      return false;
    } on MissingPluginException {
      return false;
    }
  }

  /// Atur channel [channelId] supaya menembus DND (native:
  /// NotificationChannel.setBypassDnd(true)). Mengembalikan true
  /// hanya bila izin DND sudah diberikan — tanpa izin, Android
  /// mengabaikan pengaturan ini.
  static Future<bool> applyBypassDnd(String channelId) async {
    try {
      final applied = await _channel.invokeMethod<bool>(
        'applyBypassDnd',
        <String, dynamic>{'channelId': channelId},
      );
      return applied ?? false;
    } on PlatformException {
      return false;
    } on MissingPluginException {
      return false;
    }
  }

  /// Buka halaman Pengaturan sistem "Akses Jangan Ganggu" untuk
  /// aplikasi ini (deep-link paket; fallback ke halaman umum bila
  /// perangkat tidak mendukungnya).
  static Future<void> openSettings() async {
    try {
      await _channel.invokeMethod<void>('openDndSettings');
    } on PlatformException {
      // Tidak ada yang bisa dilakukan dari sini; status tetap
      // "belum diizinkan" dan panduan tetap bisa dibuka lagi.
    } on MissingPluginException {
      // Sama seperti di atas.
    }
  }
}

/// Panduan satu kali HANYA bila izin belum diberikan DAN panduan
/// belum pernah ditampilkan. Statusnya sendiri ditampilkan selalu.
bool shouldShowDndGuide({
  required bool granted,
  required bool guideShown,
}) =>
    !granted && !guideShown;
