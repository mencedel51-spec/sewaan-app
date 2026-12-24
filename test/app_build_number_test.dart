// Pengunci angka build (cacat 24 Des 2026): pubspec +77 tetapi
// appBuildNumber 76 membuat pengguna build terbaru ditagih
// pembaruan terus. Uji ini gagal bila keduanya tidak sama,
// sehingga workflow build berhenti sebelum APK dibuat.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sewaan/core/app_update.dart';

void main() {
  test('appBuildNumber sama persis dengan pubspec version +N', () {
    final pubspec = File('pubspec.yaml').readAsStringSync();
    final match = RegExp(
      r'^version:\s*\d+\.\d+\.\d+\+(\d+)\s*$',
      multiLine: true,
    ).firstMatch(pubspec);
    expect(match, isNotNull, reason: 'version +N tidak ditemukan');
    expect(
      appBuildNumber,
      int.parse(match!.group(1)!),
      reason:
          'Naikkan appBuildNumber di lib/core/app_update.dart '
          'bersama pubspec.yaml setiap rilis.',
    );
  });

  test('tombol unduh pembaruan ke Uptodown resmi, bukan APK mentah',
      () {
    expect(
      consumerDownloadUrl,
      'https://sewaan.en.uptodown.com/android',
    );
    expect(
      partnerDownloadUrl,
      'https://sewaan-mitra.en.uptodown.com/android',
    );
  });
}
