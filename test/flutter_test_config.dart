import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';

/// Golden comparator yang mentolerir perbedaan piksel kecil (<= 1%).
/// Golden dibuat di Codespace, runner GitHub Actions memakai font sistem
/// yang sedikit berbeda sehingga anti-aliasing teks bergeser ~0,4-0,6%.
/// Aturan kontras Riki tetap dijaga oleh asersi rasio di tiap test;
/// golden di sini hanya penjaga regresi visual kasar (perubahan warna/
/// teks yang nyata mengubah jauh lebih dari 1% piksel).
class TolerantGoldenComparator extends LocalFileComparator {
  TolerantGoldenComparator(Uri testFile) : super(testFile);

  static const double maxDiffPercent = 1.0;

  @override
  Future<bool> compare(Uint8List imageBytes, Uri golden) async {
    final goldenBytes = await getGoldenBytes(golden);
    final testImage = await _decode(imageBytes);
    final goldenImage = await _decode(Uint8List.fromList(goldenBytes));
    if (testImage.width != goldenImage.width ||
        testImage.height != goldenImage.height) {
      return false;
    }
    final testData =
        await testImage.toByteData(format: ui.ImageByteFormat.rawRgba);
    final goldenData =
        await goldenImage.toByteData(format: ui.ImageByteFormat.rawRgba);
    if (testData == null || goldenData == null) return false;
    final a = testData.buffer.asUint8List();
    final b = goldenData.buffer.asUint8List();
    var diffPixels = 0;
    final totalPixels = testImage.width * testImage.height;
    for (var i = 0; i < a.length; i += 4) {
      if (a[i] != b[i] ||
          a[i + 1] != b[i + 1] ||
          a[i + 2] != b[i + 2] ||
          a[i + 3] != b[i + 3]) {
        diffPixels++;
      }
    }
    final diffPercent = diffPixels / totalPixels * 100;
    if (diffPercent > maxDiffPercent) {
      return super.compare(imageBytes, golden);
    }
    return true;
  }

  Future<ui.Image> _decode(Uint8List bytes) async {
    final codec = await ui.instantiateImageCodec(bytes);
    final frame = await codec.getNextFrame();
    return frame.image;
  }
}

Future<void> testExecutable(FutureOr<void> Function() testMain) async {
  goldenFileComparator =
      TolerantGoldenComparator(Uri.parse('test/flutter_test_config.dart'));
  await testMain();
}
