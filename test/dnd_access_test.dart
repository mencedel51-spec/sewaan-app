// Akses "Jangan Ganggu" (Phase 26): wrapper MethodChannel
// sewaan/dnd_access + logika panduan satu kali.
//
// Batasan jujur: tanpa izin mitra di Pengaturan sistem, Android
// tidak mengizinkan bunyi menembus senyap — wrapper tidak pernah
// mengklaim sebaliknya; bila native tidak menjawab, hasilnya false.
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sewaan/core/dnd_access.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('sewaan/dnd_access');

  group('DndAccess (Phase 26)', () {
    tearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null);
    });

    test('isGranted mengembalikan jawaban native', () async {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (MethodCall call) async {
        expect(call.method, 'isDndAccessGranted');
        return true;
      });
      expect(await DndAccess.isGranted(), isTrue);
    });

    test('isGranted false bila native menjawab false', () async {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (MethodCall call) async {
        return false;
      });
      expect(await DndAccess.isGranted(), isFalse);
    });

    test('isGranted false bila native melempar (bukan crash)', () async {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (MethodCall call) async {
        throw PlatformException(code: 'UNAVAILABLE');
      });
      expect(await DndAccess.isGranted(), isFalse);
    });

    test('applyBypassDnd mengirim channelId dan mengembalikan jawaban',
        () async {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (MethodCall call) async {
        expect(call.method, 'applyBypassDnd');
        expect(call.arguments['channelId'], 'sewaan_new_order_v3');
        return true;
      });
      expect(
        await DndAccess.applyBypassDnd('sewaan_new_order_v3'),
        isTrue,
      );
    });

    test('applyBypassDnd false bila izin belum diberikan', () async {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (MethodCall call) async {
        return false;
      });
      expect(
        await DndAccess.applyBypassDnd('sewaan_new_order_v3'),
        isFalse,
      );
    });

    test('openSettings memanggil metode native yang benar', () async {
      var called = false;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (MethodCall call) async {
        expect(call.method, 'openDndSettings');
        called = true;
        return null;
      });
      await DndAccess.openSettings();
      expect(called, isTrue);
    });
  });

  group('shouldShowDndGuide (Phase 26)', () {
    test('hanya bila belum diizinkan DAN panduan belum tampil', () {
      expect(
        shouldShowDndGuide(granted: false, guideShown: false),
        isTrue,
      );
      expect(
        shouldShowDndGuide(granted: true, guideShown: false),
        isFalse,
      );
      expect(
        shouldShowDndGuide(granted: false, guideShown: true),
        isFalse,
      );
      expect(
        shouldShowDndGuide(granted: true, guideShown: true),
        isFalse,
      );
    });
  });
}
