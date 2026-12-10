// Kartu kategori Beranda terbaca penuh (Phase 30).
//
// Cacat yang ditutup (laporan Riki 11 Des 04:34 WIB + screenshot
// Beranda mode gelap): nama dan deskripsi kategori TERPOTONG —
// "Sewa Kebutuhan Ha…" dan "Belanja harian, antar jemput, d…".
// Test ini memompa kartu di lebar kolom grid yang sebenarnya
// (viewport 360px, kartu ~159px) dengan data ASLI terpanjang dari
// seed (nama 24 karakter, deskripsi 58 karakter) dan memastikan
// TIDAK ADA teks yang terpotong: RenderParagraph.didExceedMaxLines
// harus false untuk judul dan deskripsi (ellipsis adalah efek render,
// jadi find.text saja tidak cukup — teks lengkap tetap ada di data
// walau tampilannya terpotong).
//
// Font: test memakai DejaVuSans asli (seperti contrast test) supaya
// metrik teksnya realistis — font bawaan widget test jauh lebih lebar
// dari font HP dan akan memotong teks yang di HP aslinya muat.
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sewaan/app/theme.dart';
import 'package:sewaan/widgets/beranda_category_card.dart';

Future<void> _tryLoadFont(String family, String path) async {
  try {
    final file = File(path);
    if (!await file.exists()) return;
    final bytes = await file.readAsBytes();
    final loader = FontLoader(family)
      ..addFont(Future.value(ByteData.sublistView(bytes)));
    await loader.load();
  } catch (_) {
    // Abaikan; tes tetap jalan dengan font bawaan.
  }
}

/// Apakah [text] terpotong (ellipsis) saat dirender?
bool _isTruncated(WidgetTester tester, String text) {
  final paragraph =
      tester.renderObject<RenderParagraph>(find.text(text));
  return paragraph.didExceedMaxLines;
}

Future<void> _pumpCard(
  WidgetTester tester, {
  required String title,
  required String description,
  double textScaler = 1.0,
}) async {
  // Viewport 360x640 logis (HP 720p) seperti screenshot Riki.
  tester.view.physicalSize = const Size(720, 1280);
  tester.view.devicePixelRatio = 2.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);

  // Lebar sel grid Beranda: (360 - padding 32 - spacing 10) / 2.
  // Tinggi sel: lebar / 0.72 (childAspectRatio grid Phase 30).
  const cellWidth = 159.0;
  const cellHeight = cellWidth / 0.72;
  await tester.pumpWidget(
    MaterialApp(
      theme: SewaanTheme.light.copyWith(
        textTheme: SewaanTheme.light.textTheme.apply(
          fontFamily: 'DejaVuSans',
        ),
      ),
      darkTheme: SewaanTheme.dark.copyWith(
        textTheme: SewaanTheme.dark.textTheme.apply(
          fontFamily: 'DejaVuSans',
        ),
      ),
      home: MediaQuery(
        data: MediaQueryData(
          textScaler: TextScaler.linear(textScaler),
        ),
        child: Scaffold(
          body: Center(
            child: SizedBox(
              width: cellWidth,
              height: cellHeight,
              child: BerandaCategoryCard(
                icon: Icons.home_repair_service,
                title: title,
                description: description,
                onTap: () {},
              ),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  setUpAll(() async {
    await _tryLoadFont(
      'DejaVuSans',
      '/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf',
    );
  });

  // Data asli terpanjang dari seed (supabase/seed.sql).
  const longestTitle = 'Sewa Teknisi & Perbaikan';
  const longestDescription =
      'Cuci motor/mobil, servis ringan, ganti oli, dan tambal ban.';
  const truncatedTitle = 'Sewa Kebutuhan Harian';
  const truncatedDescription =
      'Belanja harian, antar jemput, dan titip barang.';

  group('BerandaCategoryCard terbaca penuh (Phase 30)', () {
    testWidgets('judul + deskripsi terpanjang tampil penuh',
        (tester) async {
      await _pumpCard(
        tester,
        title: longestTitle,
        description: longestDescription,
      );
      expect(find.text(longestTitle), findsOneWidget);
      expect(find.text(longestDescription), findsOneWidget);
      expect(_isTruncated(tester, longestTitle), isFalse);
      expect(_isTruncated(tester, longestDescription), isFalse);
      expect(tester.takeException(), isNull);
    });

    testWidgets('kasus dari screenshot Riki tampil penuh', (tester) async {
      await _pumpCard(
        tester,
        title: truncatedTitle,
        description: truncatedDescription,
      );
      expect(_isTruncated(tester, truncatedTitle), isFalse);
      expect(_isTruncated(tester, truncatedDescription), isFalse);
      expect(tester.takeException(), isNull);
    });

    testWidgets('kartu Kontrakan tampil penuh', (tester) async {
      await _pumpCard(
        tester,
        title: 'Sewa Kontrakan',
        description: 'Bayar dulu lewat aplikasi, survei dulu boleh',
      );
      expect(_isTruncated(tester, 'Sewa Kontrakan'), isFalse);
      expect(
        _isTruncated(
          tester,
          'Bayar dulu lewat aplikasi, survei dulu boleh',
        ),
        isFalse,
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('font sistem diperbesar 1.3x: judul tetap penuh, '
        'tidak overflow', (tester) async {
      await _pumpCard(
        tester,
        title: longestTitle,
        description: longestDescription,
        textScaler: 1.3,
      );
      expect(_isTruncated(tester, longestTitle), isFalse);
      expect(tester.takeException(), isNull);
    });

    testWidgets('ketuk kartu memanggil onTap', (tester) async {
      var tapped = false;
      tester.view.physicalSize = const Size(720, 1280);
      tester.view.devicePixelRatio = 2.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: BerandaCategoryCard(
              icon: Icons.home,
              title: 'Sewa Kontrakan',
              description: 'Bayar dulu lewat aplikasi, survei dulu boleh',
              onTap: () => tapped = true,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Sewa Kontrakan'));
      expect(tapped, isTrue);
    });
  });
}
