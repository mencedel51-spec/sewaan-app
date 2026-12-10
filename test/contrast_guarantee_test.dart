// Verifikasi kontras (aturan baru 9 Des 2026): setiap pasangan teks/latar
// wajib lolos di mode terang DAN mode gelap.
//  - Kartu Garansi 7 hari: latar mint eksplisit #E8F5EE + judul Charcoal
//    #172A35 (SewaanColors.onLight) + isi #3D5261 (onLightSoft) + ikon
//    #006B4F. Semua eksplisit, sama di kedua mode.
//  - Placeholder pencarian: hint di atas fill input tema (putih di mode
//    terang, #1E2E38 di mode gelap; hint gelap #9DB3A8).
//  - Pasangan tema Beranda: tombol Pengaduan/Bantuan + kartu kategori.
// Rasio kontras WCAG dihitung dari warna AKTUAL yang dirender, dan golden
// screenshot (dengan font DejaVu asli) membuktikan keterbacaan visual.
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sewaan/app/theme.dart';
import 'package:sewaan/widgets/guarantee_banner.dart';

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

/// Rasio kontras WCAG (1.0-21.0). Teks normal wajib >= 4.5.
double contrast(Color a, Color b) {
  final l1 = _luminance(a);
  final l2 = _luminance(b);
  return (math.max(l1, l2) + 0.05) / (math.min(l1, l2) + 0.05);
}

String _hex(Color c) =>
    '#${c.toARGB32().toRadixString(16).padLeft(8, '0').substring(2).toUpperCase()}';

/// Warna teks efektif label sebuah tombol (dari Text.style, atau dari
/// DefaultTextStyle yang dipasang ButtonStyle).
Color _labelColor(WidgetTester tester, Finder buttonFinder) {
  final textFinder = find.descendant(
    of: buttonFinder,
    matching: find.byType(Text),
  );
  final t = tester.widget<Text>(textFinder);
  final c = t.style?.color;
  if (c != null) return c;
  return DefaultTextStyle.of(tester.element(textFinder)).style.color!;
}

ThemeData _withFont(ThemeData t) =>
    t.copyWith(textTheme: t.textTheme.apply(fontFamily: 'DejaVuSans'));

Future<void> _tryLoadFont(String family, String path) async {
  try {
    final file = File(path);
    if (!await file.exists()) return;
    final bytes = await file.readAsBytes();
    final loader = FontLoader(family)
      ..addFont(Future.value(ByteData.sublistView(bytes)));
    await loader.load();
  } catch (_) {
    // Abaikan; tes kontras tetap jalan dengan font bawaan.
  }
}

Future<void> _loadFonts() async {
  await _tryLoadFont(
    'DejaVuSans',
    '/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf',
  );
  final home = Platform.environment['HOME'] ?? '';
  await _tryLoadFont(
    'MaterialIcons',
    '$home/flutter/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf',
  );
}

void main() {
  setUpAll(() async {
    await _loadFonts();
  });
  group('Kartu Garansi 7 hari', () {
    for (final mode in <ThemeMode>[ThemeMode.light, ThemeMode.dark]) {
      testWidgets('terbaca di mode ${mode.name}', (tester) async {
        await tester.pumpWidget(
          MaterialApp(
            theme: _withFont(SewaanTheme.light),
            darkTheme: _withFont(SewaanTheme.dark),
            themeMode: mode,
            home: const Scaffold(
              body: SingleChildScrollView(child: GuaranteeBanner()),
            ),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));

        final banner = find.byType(GuaranteeBanner);
        final cardColor = tester
            .widget<Card>(
              find.descendant(of: banner, matching: find.byType(Card)),
            )
            .color!;
        final texts = tester
            .widgetList<Text>(
              find.descendant(of: banner, matching: find.byType(Text)),
            )
            .toList();
        expect(texts.length, 2);
        final titleColor = texts[0].style!.color!;
        final bodyColor = texts[1].style!.color!;
        final iconColor = tester
            .widget<Icon>(
              find.descendant(of: banner, matching: find.byType(Icon)),
            )
            .color!;
        final titleRatio = contrast(titleColor, cardColor);
        final bodyRatio = contrast(bodyColor, cardColor);
        final iconRatio = contrast(iconColor, cardColor);
        // ignore: avoid_print
        print(
          'GARANSI mode=${mode.name} kartu=${_hex(cardColor)} '
          'judul=${_hex(titleColor)} rasio=${titleRatio.toStringAsFixed(2)} '
          'isi=${_hex(bodyColor)} rasio=${bodyRatio.toStringAsFixed(2)} '
          'ikon=${_hex(iconColor)} rasio=${iconRatio.toStringAsFixed(2)}',
        );
        expect(
          cardColor,
          const Color(0xFFE8F5EE),
          reason: 'latar kartu mint eksplisit, sama di kedua mode',
        );
        expect(titleColor, SewaanColors.onLight);
        expect(bodyColor, SewaanColors.onLightSoft);
        expect(titleRatio, greaterThanOrEqualTo(4.5));
        expect(bodyRatio, greaterThanOrEqualTo(4.5));
        expect(iconRatio, greaterThanOrEqualTo(3.0));
        await expectLater(
          banner,
          matchesGoldenFile('goldens/guarantee_banner_${mode.name}.png'),
        );
      });
    }
  });

  group('Placeholder pencarian', () {
    const hint = 'Cari layanan atau mitra, contoh: kuli, pijit';
    for (final mode in <ThemeMode>[ThemeMode.light, ThemeMode.dark]) {
      testWidgets('hint terbaca di mode ${mode.name}', (tester) async {
        await tester.pumpWidget(
          MaterialApp(
            theme: _withFont(SewaanTheme.light),
            darkTheme: _withFont(SewaanTheme.dark),
            themeMode: mode,
            home: const Scaffold(
              body: Padding(
                padding: EdgeInsets.all(16),
                child: TextField(decoration: InputDecoration(hintText: hint)),
              ),
            ),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));

        final hintColor = tester.widget<Text>(find.text(hint)).style?.color;
        expect(
          hintColor,
          isNotNull,
          reason: 'hint harus punya warna eksplisit yang bisa diukur',
        );
        final theme = Theme.of(tester.element(find.byType(TextField)));
        final fillColor = theme.inputDecorationTheme.fillColor!;
        final ratio = contrast(hintColor!, fillColor);
        // ignore: avoid_print
        print(
          'SEARCH mode=${mode.name} hint=${_hex(hintColor)} '
          'fill=${_hex(fillColor)} rasio=${ratio.toStringAsFixed(2)}',
        );
        expect(ratio, greaterThanOrEqualTo(4.5));
        await expectLater(
          find.byType(TextField),
          matchesGoldenFile('goldens/search_hint_${mode.name}.png'),
        );
      });
    }
  });

  group('Pasangan tema Beranda (sweep)', () {
    for (final mode in <ThemeMode>[ThemeMode.light, ThemeMode.dark]) {
      testWidgets('tombol + kartu kategori lolos di mode ${mode.name}', (
        tester,
      ) async {
        await tester.pumpWidget(
          MaterialApp(
            theme: _withFont(SewaanTheme.light),
            darkTheme: _withFont(SewaanTheme.dark),
            themeMode: mode,
            home: Scaffold(
              body: SingleChildScrollView(
                child: Column(
                  children: [
                    FilledButton.icon(
                      onPressed: () {},
                      icon: const Icon(Icons.support_agent),
                      label: const Text('Bantuan'),
                    ),
                    OutlinedButton.icon(
                      onPressed: () {},
                      icon: const Icon(Icons.report),
                      label: const Text('Pengaduan'),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
        final theme = Theme.of(tester.element(find.byType(FilledButton)));
        final filledBg = tester
            .widgetList<Material>(
              find.descendant(
                of: find.byType(FilledButton),
                matching: find.byType(Material),
              ),
            )
            .first
            .color!;
        final filledFg = _labelColor(tester, find.byType(FilledButton));
        final filledRatio = contrast(filledFg, filledBg);
        final outlinedFg = _labelColor(tester, find.byType(OutlinedButton));
        final scaffoldBg = theme.scaffoldBackgroundColor;
        final outlinedRatio = contrast(outlinedFg, scaffoldBg);
        final cardColor = theme.cardTheme.color!;
        final titleColor = theme.textTheme.titleMedium!.color!;
        final bodyColor = theme.textTheme.bodyMedium!.color!;
        final iconColor = theme.colorScheme.primary;
        final titleRatio = contrast(titleColor, cardColor);
        final bodyRatio = contrast(bodyColor, cardColor);
        final iconRatio = contrast(iconColor, cardColor);
        // ignore: avoid_print
        print(
          'SWEEP mode=${mode.name} filled=${_hex(filledFg)}/${_hex(filledBg)} '
          'rasio=${filledRatio.toStringAsFixed(2)} '
          'outlined=${_hex(outlinedFg)}/${_hex(scaffoldBg)} '
          'rasio=${outlinedRatio.toStringAsFixed(2)} '
          'kartu judul=${_hex(titleColor)}/${_hex(cardColor)} '
          'rasio=${titleRatio.toStringAsFixed(2)} '
          'isi=${_hex(bodyColor)} rasio=${bodyRatio.toStringAsFixed(2)} '
          'ikon=${_hex(iconColor)} rasio=${iconRatio.toStringAsFixed(2)}',
        );
        expect(filledRatio, greaterThanOrEqualTo(4.5));
        expect(outlinedRatio, greaterThanOrEqualTo(4.5));
        expect(titleRatio, greaterThanOrEqualTo(4.5));
        expect(bodyRatio, greaterThanOrEqualTo(4.5));
        expect(iconRatio, greaterThanOrEqualTo(3.0));
      });
    }
  });
}
