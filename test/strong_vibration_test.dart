// Getar langsung yang kuat (Phase 29): wrapper MethodChannel
// sewaan/vibrate + pola getar orderan baru.
//
// Batasan jujur: getar langsung menembus mode senyap/DND karena
// memanggil android.os.Vibrator secara langsung — bukan getar
// channel notifikasi yang ditekan sistem dalam mode senyap (uji
// Riki 11 Des 04:26 WIB: bunyi jalan, getar channel tidak).
// Bila native tidak menjawab / melempar, hasilnya false —
// bukan crash — supaya polling pesanan tidak mati.
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sewaan/core/strong_vibration.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('sewaan/vibrate');

  group('StrongVibration (Phase 29)', () {
    tearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null);
    });

    test('pola getar: mulai langsung (0), kuat, total ~2,8 detik', () {
      final pattern = StrongVibration.newOrderPattern;
      expect(pattern, isNotEmpty);
      expect(pattern.first, 0);
      // Tiga kali getar 500ms + satu getar panjang 800ms.
      expect(pattern.where((v) => v == 500).length, 3);
      expect(pattern, contains(800));
      // Total durasi pola (termasuk jeda) = 2750ms.
      expect(
        pattern.reduce((a, b) => a + b),
        2750,
      );
    });

    test('vibrateNewOrder mengirim pola ke native dan mengembalikan true',
        () async {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (MethodCall call) async {
        expect(call.method, 'vibrateNewOrder');
        expect(
          (call.arguments['pattern'] as List).cast<int>(),
          StrongVibration.newOrderPattern,
        );
        return true;
      });
      expect(await StrongVibration.vibrateNewOrder(), isTrue);
    });

    test('vibrateNewOrder false bila native menjawab false', () async {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (MethodCall call) async {
        return false;
      });
      expect(await StrongVibration.vibrateNewOrder(), isFalse);
    });

    test('vibrateNewOrder false bila native melempar (bukan crash)',
        () async {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (MethodCall call) async {
        throw PlatformException(code: 'UNAVAILABLE');
      });
      expect(await StrongVibration.vibrateNewOrder(), isFalse);
    });

    test('cancel memanggil metode native yang benar', () async {
      var called = false;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (MethodCall call) async {
        expect(call.method, 'cancelVibration');
        called = true;
        return null;
      });
      await StrongVibration.cancel();
      expect(called, isTrue);
    });
  });
}
