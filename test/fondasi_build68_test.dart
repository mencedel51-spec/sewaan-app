// Build 68 fondasi: kontras chip status dua mode, normalisasi HP
// registrasi, pesan error warga tanpa istilah teknis.
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sewaan/app/theme.dart';
import 'package:sewaan/core/errors.dart';
import 'package:sewaan/core/validators.dart';

double _lin(int c) {
  final v = c / 255.0;
  return v <= 0.03928
      ? v / 12.92
      : math.pow((v + 0.055) / 1.055, 2.4) as double;
}

double _luminance(Color c) =>
    0.2126 * _lin((c.r * 255.0).round()) +
    0.7152 * _lin((c.g * 255.0).round()) +
    0.0722 * _lin((c.b * 255.0).round());

double _contrast(Color a, Color b) {
  final l1 = _luminance(a);
  final l2 = _luminance(b);
  return (math.max(l1, l2) + 0.05) / (math.min(l1, l2) + 0.05);
}

/// Latar chip efektif: warna chip 12% di atas surface mode itu.
Color _chipBackground(Color foreground, Color surface) =>
    Color.alphaBlend(foreground.withValues(alpha: 0.12), surface);

void main() {
  group('Kontras chip status pesanan (build 68)', () {
    const statuses = [
      'pending',
      'accepted',
      'on_the_way',
      'in_progress',
      'completed',
      'cancelled',
      'disputed',
      'rejected',
      'status_lain',
    ];
    const lightSurface = Colors.white;
    const lightScaffold = SewaanColors.background;
    const darkSurface = Color(0xFF1E2E38);
    const darkScaffold = Color(0xFF122019);

    for (final status in statuses) {
      test('$status terang >= 4,5 di surface + scaffold', () {
        final chip = SewaanColors.statusChipColors(status, Brightness.light);
        for (final surface in [lightSurface, lightScaffold]) {
          expect(
            _contrast(
              chip.foreground,
              _chipBackground(chip.foreground, surface),
            ),
            greaterThanOrEqualTo(4.5),
            reason: 'chip $status terang di $surface',
          );
        }
      });

      test('$status gelap >= 4,5 di surface + scaffold', () {
        final chip = SewaanColors.statusChipColors(status, Brightness.dark);
        for (final surface in [darkSurface, darkScaffold]) {
          expect(
            _contrast(
              chip.foreground,
              _chipBackground(chip.foreground, surface),
            ),
            greaterThanOrEqualTo(4.5),
            reason: 'chip $status gelap di $surface',
          );
        }
      });
    }

    test('danger gelap terbaca di surface gelap', () {
      expect(
        _contrast(SewaanColors.dangerDark, darkSurface),
        greaterThanOrEqualTo(4.5),
      );
      expect(SewaanTheme.dark.colorScheme.error, SewaanColors.dangerDark);
    });

    test('secondary/onSecondary kontras benar dua mode', () {
      for (final theme in [SewaanTheme.light, SewaanTheme.dark]) {
        expect(
          _contrast(theme.colorScheme.onSecondary, theme.colorScheme.secondary),
          greaterThanOrEqualTo(4.5),
        );
      }
    });

    test('border non-teks >= 3:1 dua mode', () {
      expect(
        _contrast(SewaanColors.border, lightSurface),
        greaterThanOrEqualTo(3.0),
      );
      expect(
        _contrast(SewaanColors.borderDark, darkSurface),
        greaterThanOrEqualTo(3.0),
      );
    });
  });

  group('Normalisasi HP registrasi (build 68)', () {
    test('format 08 menjadi +62', () {
      expect(SewaanValidators.normalizePhone('081234567890'), '+6281234567890');
    });

    test('spasi/strip/titik dibersihkan', () {
      expect(
        SewaanValidators.normalizePhone('0812-3456 7890'),
        '+6281234567890',
      );
      expect(
        SewaanValidators.normalizePhone('+62 812.3456.7890'),
        '+6281234567890',
      );
    });

    test('format 62 dan +62 tetap', () {
      expect(
        SewaanValidators.normalizePhone('6281234567890'),
        '+6281234567890',
      );
      expect(
        SewaanValidators.normalizePhone('+6281234567890'),
        '+6281234567890',
      );
    });

    test('nomor tidak valid -> null', () {
      expect(SewaanValidators.normalizePhone(null), isNull);
      expect(SewaanValidators.normalizePhone(''), isNull);
      expect(SewaanValidators.normalizePhone('0812'), isNull);
      expect(SewaanValidators.normalizePhone('bukan nomor'), isNull);
      expect(SewaanValidators.normalizePhone('081234567890123456'), isNull);
    });

    test('validator phone memakai normalisasi yang sama', () {
      expect(SewaanValidators.phone('081234567890'), isNull);
      expect(SewaanValidators.phone('0812'), isNotNull);
      expect(SewaanValidators.phone(''), isNotNull);
    });
  });

  group('Pesan error warga (build 68)', () {
    test('42501 tanpa istilah teknis', () {
      final message = SewaanErrorMessages.from(
        'PostgrestException(message: permission denied for table '
        'kontrakan_listings, code: 42501)',
      );
      expect(message, isNot(contains('42501')));
      expect(message, isNot(contains('migrasi')));
      expect(message, isNot(contains('Supabase')));
      expect(message, contains('diperbaiki'));
    });

    test('tabel belum ada tanpa istilah teknis', () {
      final message = SewaanErrorMessages.from(
        'PGRST205: Could not find the table',
      );
      expect(message, isNot(contains('Supabase Cloud')));
      expect(message, isNot(contains('Migrasi')));
      expect(message, contains('diperbaiki'));
    });

    test('sesi berakhir diarahkan masuk ulang', () {
      for (final raw in [
        'JWT expired',
        'Invalid Refresh Token: Refresh Token Not Found',
        'PGRST301: JWT expired',
      ]) {
        final message = SewaanErrorMessages.from(raw);
        expect(message, contains('Sesi Anda sudah berakhir'));
        expect(message, contains('masuk lagi'));
      }
    });
  });
}
