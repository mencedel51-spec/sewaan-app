// SEWAAN — Getar langsung yang kuat untuk orderan baru mitra
// (Phase 29, gaya ojol).
//
// DIAGNOSIS getar hilang (uji Riki 11 Des 04:26 WIB, pesanan 0011):
// bunyi orderan baru JALAN (jalur alarm, Phase 26) tapi getar TIDAK.
// Penyebabnya BUKAN kode yang salah pasang — channel v3 sudah
// `enableVibration: true` + `vibrationPattern` eksplisit. Penyebabnya
// sistem: getar dari CHANNEL NOTIFIKASI mengikuti mode dering HP.
// Dalam mode senyap, Android menekan getar notifikasi — suara jalur
// alarm lolos dari senyap, getar channel tidak. `setBypassDnd` pun
// hanya menembus DND bila izin diberikan, dan tetap tidak menjamin
// getar dalam mode senyap biasa.
//
// Perbaikannya: JANGAN mengandalkan getar channel. Picu getar
// LANGSUNG lewat `android.os.Vibrator` (MethodChannel ini). Vibrator
// yang dipanggil langsung oleh aplikasi TIDAK ditekan mode senyap
// maupun DND — itu panggilan perangkat keras, bukan notifikasi.
// Satu-satunya yang masih bisa mematikannya adalah bila getar HP
// dimatikan total di Pengaturan sistem (jarang; di luar jangkauan
// aplikasi mana pun).
//
// Semua pemanggilan native dibungkus aman (pola yang sama dengan
// DndAccess): bila channel tidak ada / native melempar, hasilnya
// false — tidak pernah melempar ke pemanggil, supaya polling pesanan
// tidak mati gara-gara getar gagal.
import 'package:flutter/services.dart';

class StrongVibration {
  StrongVibration._();

  static const MethodChannel _channel = MethodChannel('sewaan/vibrate');

  /// Pola getar orderan baru: langsung getar 500ms, jeda 150ms,
  /// getar 500ms, jeda 150ms, getar 500ms, jeda 150ms, getar 800ms.
  /// Total ~2,8 detik — panjang dan kuat, terasa di saku/tas.
  /// Angka pertama 0 = mulai langsung tanpa jeda.
  static const List<int> newOrderPattern = [
    0,
    500,
    150,
    500,
    150,
    500,
    150,
    800,
  ];

  /// Getar kuat sekali (satu pola penuh). Mengembalikan true bila
  /// perintah getar berhasil dikirim ke native.
  static Future<bool> vibrateNewOrder() async {
    try {
      final ok = await _channel.invokeMethod<bool>(
        'vibrateNewOrder',
        <String, dynamic>{'pattern': newOrderPattern},
      );
      return ok ?? false;
    } on PlatformException {
      return false;
    } on MissingPluginException {
      return false;
    }
  }

  /// Hentikan getar yang sedang berjalan (bila ada).
  static Future<void> cancel() async {
    try {
      await _channel.invokeMethod<void>('cancelVibration');
    } on PlatformException {
      // Tidak ada yang bisa dilakukan; getar berhenti sendiri.
    } on MissingPluginException {
      // Sama seperti di atas.
    }
  }
}
