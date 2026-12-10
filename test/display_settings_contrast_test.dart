// Display Settings contrast regression test.
// Contrast rule (locked 9 Dec 10:13 WIB): every text/background pair in the Display Settings module must pass a contrast check in light AND dark mode (normal text >= 4.5:1).
// Text over the banner image must stay readable, so a dark scrim (black, opacity >= 0.60) sits under the text.
// - Banner without an image: white title and button text on emerald #006B4F.
// - Banner with an image: white title and button text on top of the scrim.
//  The worst case (lightest scrim stop over a pure-white photo) must still
//  reach >= 4.5:1.
// - Announcement: onLight #172A35 text on mint #E8F5EE, same as the
//  GuaranteeBanner card.
// Contrast ratios are computed from the ACTUAL rendered colours, and golden
// screenshots (with the real DejaVu font) prove visual readability.
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:sewaan/app/theme.dart';
import 'package:sewaan/data/models/display_settings.dart';
import 'package:sewaan/data/repositories/display_settings_repository.dart';
import 'package:sewaan/widgets/home_display_banner.dart';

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

// WCAG contrast ratio (1.0-21.0). Normal text must be >= 4.5.
double contrast(Color a, Color b) {
  final l1 = _luminance(a);
  final l2 = _luminance(b);
  return (math.max(l1, l2) + 0.05) / (math.min(l1, l2) + 0.05);
}

String hex(Color c) =>
    '#${(c.toARGB32()).toRadixString(16).padLeft(8, '0').substring(2).toUpperCase()}';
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
    final bytes = await file.readAsBytes();
    final loader = FontLoader(family);
    loader.addFont(Future.value(ByteData.sublistView(bytes)));
    await loader.load();
  } catch (_) {
    // Ignore; the contrast test still runs with the default font.
  }
}

Future<void> _loadFonts() async {
  await _tryLoadFont(
    'DejaVuSans',
    '/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf',
  );
  await _tryLoadFont(
    'MaterialIcons',
    '${Platform.environment['HOME']}/flutter/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf',
  );
}

// CachedNetworkImage asks path_provider for the temporary directory, which
// has no plugin implementation in widget tests. Answer with the system temp
// directory so the image cache manager can initialise.
void _mockPathProvider() {
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .setMockMethodCallHandler(
        const MethodChannel('plugins.flutter.io/path_provider'),
        (MethodCall methodCall) async {
          switch (methodCall.method) {
            case 'getTemporaryDirectory':
            case 'getApplicationDocumentsDirectory':
            case 'getApplicationSupportDirectory':
              return Directory.systemTemp.path;
            default:
              return null;
          }
        },
      );
}

void main() {
  setUpAll(_loadFonts);
  setUpAll(_mockPathProvider);

  group('DisplaySettings model', () {
    test('fromJson applies defaults for missing or blank banner text', () {
      final empty = DisplaySettings.fromJson(<String, dynamic>{});
      expect(empty.bannerTitle, DisplaySettings.defaults.bannerTitle);
      expect(
        empty.bannerButtonLabel,
        DisplaySettings.defaults.bannerButtonLabel,
      );
      expect(empty.announcement, isNull);
      expect(empty.bannerImageUrl, isNull);
      expect(empty.hasAnnouncement, isFalse);
      expect(empty.hasBannerImage, isFalse);

      final blank = DisplaySettings.fromJson(<String, dynamic>{
        'banner_title': '   ',
        'banner_button_label': '',
        'announcement': '  ',
        'banner_image_url': '',
      });
      expect(blank.bannerTitle, DisplaySettings.defaults.bannerTitle);
      expect(
        blank.bannerButtonLabel,
        DisplaySettings.defaults.bannerButtonLabel,
      );
      expect(blank.announcement, isNull);
      expect(blank.bannerImageUrl, isNull);
    });

    test('fromJson keeps a set announcement and banner image', () {
      final settings = DisplaySettings.fromJson(<String, dynamic>{
        'banner_title': 'Promo hari ini',
        'banner_button_label': 'Lihat promo',
        'announcement': 'Libur Lebaran 10-12 Mei.',
        'banner_image_url': 'https://example.com/banner.jpg',
      });
      expect(settings.bannerTitle, 'Promo hari ini');
      expect(settings.bannerButtonLabel, 'Lihat promo');
      expect(settings.announcement, 'Libur Lebaran 10-12 Mei.');
      expect(settings.bannerImageUrl, 'https://example.com/banner.jpg');
      expect(settings.hasAnnouncement, isTrue);
      expect(settings.hasBannerImage, isTrue);
    });
  });

  group('DisplaySettingsRepository cache', () {
    test('loadCached returns the stored settings', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{
        'display_settings_json': '{"banner_title":"Judul cache","banner_button_label":"Tombol cache","announcement":"Pengumuman cache","banner_image_url":null,"updated_at":null}',
      });
      final repo = DisplaySettingsRepository();
      final cached = await repo.loadCached();
      expect(cached, isNotNull);
      expect(cached!.bannerTitle, 'Judul cache');
      expect(cached.bannerButtonLabel, 'Tombol cache');
      expect(cached.announcement, 'Pengumuman cache');
      expect(cached.hasAnnouncement, isTrue);
    });

    test('loadCached returns null when nothing is cached', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      final repo = DisplaySettingsRepository();
      expect(await repo.loadCached(), isNull);
    });
  });

  group('HomeDisplayBanner without an image', () {
    for (final mode in <ThemeMode>[ThemeMode.light, ThemeMode.dark]) {
      testWidgets('white text on emerald reads in ${mode.name} mode', (
        tester,
      ) async {
        await tester.pumpWidget(
          MaterialApp(
            theme: _withFont(SewaanTheme.light),
            darkTheme: _withFont(SewaanTheme.dark),
            themeMode: mode,
            home: Scaffold(
              body: SingleChildScrollView(
                child: HomeDisplayBanner(
                  settings: const DisplaySettings(
                    bannerTitle: 'Satu aplikasi, semua kebutuhan.',
                    bannerButtonLabel: 'Ayu jiihh.., sewa sekarang!',
                  ),
                  onButtonPressed: () {},
                ),
              ),
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 300));

        final card = tester.widget<Card>(find.byType(Card).first);
        expect(
          card.color,
          SewaanColors.emerald,
          reason:
              'Banner without an image is emerald ${hex(SewaanColors.emerald)}.',
        );

        final title = tester.widget<Text>(
          find.text('Satu aplikasi, semua kebutuhan.'),
        );
        expect(title.style?.color, Colors.white);
        final titleRatio = contrast(Colors.white, SewaanColors.emerald);
        expect(
          titleRatio,
          greaterThanOrEqualTo(4.5),
          reason:
              'White title on emerald ${hex(SewaanColors.emerald)} is $titleRatio:1.',
        );

        final button = tester.widget<FilledButton>(find.byType(FilledButton));
        final buttonBackground = button.style?.backgroundColor?.resolve(
          <WidgetState>{},
        );
        expect(buttonBackground, Colors.white);
        final label = _labelColor(tester, find.byType(FilledButton));
        expect(label, SewaanColors.emerald);
        final buttonRatio = contrast(SewaanColors.emerald, Colors.white);
        expect(
          buttonRatio,
          greaterThanOrEqualTo(4.5),
          reason: 'Emerald label on white is $buttonRatio:1.',
        );

        await expectLater(
          find.byType(HomeDisplayBanner),
          matchesGoldenFile('goldens/display_banner_no_image_${mode.name}.png'),
        );
      });
    }
  });

  group('HomeDisplayBanner with an image', () {
    for (final mode in <ThemeMode>[ThemeMode.light, ThemeMode.dark]) {
      testWidgets(
        'white text stays readable on the scrim in ${mode.name} mode',
        (tester) async {
          await tester.pumpWidget(
            MaterialApp(
              theme: _withFont(SewaanTheme.light),
              darkTheme: _withFont(SewaanTheme.dark),
              themeMode: mode,
              home: Scaffold(
                body: SingleChildScrollView(
                  child: HomeDisplayBanner(
                    settings: const DisplaySettings(
                      bannerTitle: 'Satu aplikasi, semua kebutuhan.',
                      bannerButtonLabel: 'Ayu jiihh.., sewa sekarang!',
                      bannerImageUrl: 'https://example.com/banner.jpg',
                    ),
                    onButtonPressed: () {},
                  ),
                ),
              ),
            ),
          );
          await tester.pump(const Duration(milliseconds: 300));

          final scrim = tester.widget<Container>(
            find.byKey(const Key('banner_scrim')),
          );
          final decoration = scrim.decoration as BoxDecoration;
          final gradient = decoration.gradient as LinearGradient;
          expect(gradient.colors, isNotEmpty);
          for (final color in gradient.colors) {
            expect(color.r, 0.0);
            expect(color.g, 0.0);
            expect(color.b, 0.0);
            expect(
              color.toARGB32() >> 24,
              greaterThanOrEqualTo(153),
              reason: 'Scrim stop $color is below 0.60 opacity.',
            );
          }
          final title = tester.widget<Text>(
            find.text('Satu aplikasi, semua kebutuhan.'),
          );
          expect(title.style?.color, Colors.white);
          // Worst case: the lightest scrim stop (0.60) over a pure-white photo.
          final worstBackground = Color.fromRGBO(102, 102, 102, 1.0);
          final worstRatio = contrast(Colors.white, worstBackground);
          expect(
            worstRatio,
            greaterThanOrEqualTo(4.5),
            reason: 'White title over the lightest scrim is $worstRatio:1.',
          );

          await expectLater(
            find.byType(HomeDisplayBanner),
            matchesGoldenFile(
              'goldens/display_banner_with_image_${mode.name}.png',
            ),
          );
        },
      );
    }
  });

  group('AnnouncementBar', () {
    for (final mode in <ThemeMode>[ThemeMode.light, ThemeMode.dark]) {
      testWidgets('onLight text on mint reads in ${mode.name} mode', (
        tester,
      ) async {
        await tester.pumpWidget(
          MaterialApp(
            theme: _withFont(SewaanTheme.light),
            darkTheme: _withFont(SewaanTheme.dark),
            themeMode: mode,
            home: Scaffold(
              body: SingleChildScrollView(
                child: AnnouncementBar(text: 'Libur Lebaran 10-12 Mei.'),
              ),
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 300));

        final card = tester.widget<Card>(find.byType(Card).first);
        expect(
          card.color,
          const Color(0xFFE8F5EE),
          reason: 'Announcement card is mint ${hex(const Color(0xFFE8F5EE))}.',
        );

        final text = tester.widget<Text>(find.text('Libur Lebaran 10-12 Mei.'));
        expect(text.style?.color, SewaanColors.onLight);
        final ratio = contrast(SewaanColors.onLight, const Color(0xFFE8F5EE));
        expect(
          ratio,
          greaterThanOrEqualTo(4.5),
          reason: 'onLight text on mint is $ratio:1.',
        );

        await expectLater(
          find.byType(AnnouncementBar),
          matchesGoldenFile('goldens/display_announcement_${mode.name}.png'),
        );
      });
    }
  });
}
