import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sewaan/app/theme.dart';
import 'package:sewaan/core/partner_sort.dart';
import 'package:sewaan/data/models/partner.dart';
import 'package:sewaan/data/models/service.dart';
import 'package:sewaan/features/customer/partner_sort_control.dart';

String readMigration(String name) =>
    File('supabase/migrations/$name').readAsStringSync();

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

PartnerService _offer({
  required String id,
  required int price,
  double rating = 0,
  int ratingCount = 0,
}) =>
    PartnerService(
      id: id,
      partnerId: 'p-$id',
      serviceId: 's1',
      price: price,
      partner: Partner(
        profileId: 'p-$id',
        displayName: 'Mitra $id',
        ratingAvg: rating,
        ratingCount: ratingCount,
      ),
    );

List<String> _ids(List<PartnerService> offers) =>
    offers.map((o) => o.id).toList();

void main() {
  group('sortPartnerOffers — Termurah (Phase 33)', () {
    test('harga naik; harga sama mempertahankan urutan asal', () {
      final offers = [
        _offer(id: 'b', price: 100000),
        _offer(id: 'a', price: 75000),
        _offer(id: 'c', price: 100000),
      ];
      expect(
        _ids(sortPartnerOffers(offers, PartnerSort.cheapest)),
        ['a', 'b', 'c'],
      );
      // Daftar asli tidak diubah.
      expect(_ids(offers), ['b', 'a', 'c']);
    });

    test('daftar kosong tetap kosong', () {
      expect(sortPartnerOffers([], PartnerSort.cheapest), isEmpty);
    });
  });

  group('sortPartnerOffers — Rating Tertinggi (Phase 33)', () {
    test('rating turun; seri -> ulasan turun; seri lagi -> harga naik', () {
      final offers = [
        _offer(id: 'a', price: 100000, rating: 4.5, ratingCount: 3),
        _offer(id: 'b', price: 120000, rating: 4.8, ratingCount: 1),
        _offer(id: 'c', price: 90000, rating: 4.5, ratingCount: 12),
        _offer(id: 'd', price: 80000, rating: 4.5, ratingCount: 3),
      ];
      expect(
        _ids(sortPartnerOffers(offers, PartnerSort.topRated)),
        ['b', 'c', 'd', 'a'],
      );
    });

    test('mitra tanpa rating jatuh paling bawah', () {
      final offers = [
        _offer(id: 'a', price: 50000),
        _offer(id: 'b', price: 200000, rating: 3.0, ratingCount: 1),
      ];
      expect(
        _ids(sortPartnerOffers(offers, PartnerSort.topRated)),
        ['b', 'a'],
      );
    });
  });

  group('sortPartnerOffers — Terdekat (Phase 33)', () {
    test('jarak naik; seri -> harga naik', () {
      final offers = [
        _offer(id: 'a', price: 100000),
        _offer(id: 'b', price: 90000),
        _offer(id: 'c', price: 80000),
      ];
      final distances = {'p-a': 2.5, 'p-b': 0.8, 'p-c': 0.8};
      expect(
        _ids(
          sortPartnerOffers(
            offers,
            PartnerSort.nearest,
            distancesKm: distances,
          ),
        ),
        ['c', 'b', 'a'],
      );
    });

    test('jarak tidak diketahui -> paling bawah, bukan ditebak', () {
      final offers = [
        _offer(id: 'a', price: 100000),
        _offer(id: 'b', price: 90000),
        _offer(id: 'c', price: 80000),
      ];
      final distances = {'p-b': 0.8};
      expect(
        _ids(
          sortPartnerOffers(
            offers,
            PartnerSort.nearest,
            distancesKm: distances,
          ),
        ),
        ['b', 'c', 'a'],
      );
    });

    test('tanpa peta jarak -> kembali ke urutan harga', () {
      final offers = [
        _offer(id: 'a', price: 100000),
        _offer(id: 'b', price: 90000),
      ];
      expect(
        _ids(sortPartnerOffers(offers, PartnerSort.nearest)),
        ['b', 'a'],
      );
    });
  });

  group('formatDistanceKm (Phase 33)', () {
    test('di bawah 1 km -> meter; 1 km ke atas -> km koma Indonesia', () {
      expect(formatDistanceKm(0.8), '±800 m');
      expect(formatDistanceKm(0.05), '±50 m');
      expect(formatDistanceKm(1.24), '±1,2 km');
      expect(formatDistanceKm(1.25), '±1,3 km');
      expect(formatDistanceKm(12.0), '±12,0 km');
    });
  });

  group('PartnerSortControl (Phase 33)', () {
    Future<void> pump(
      WidgetTester tester, {
      PartnerSort sort = PartnerSort.cheapest,
      bool busy = false,
      void Function(PartnerSort)? onChanged,
    }) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: PartnerSortControl(
              sort: sort,
              busy: busy,
              onChanged: onChanged ?? (_) {},
            ),
          ),
        ),
      );
      await tester.pump();
    }

    testWidgets('tiga pilihan tampil; ketukan memanggil onChanged',
        (tester) async {
      PartnerSort? picked;
      await pump(tester, onChanged: (s) => picked = s);
      expect(find.text('Termurah'), findsOneWidget);
      expect(find.text('Terdekat'), findsOneWidget);
      expect(find.text('Rating Tertinggi'), findsOneWidget);
      await tester.tap(find.text('Rating Tertinggi'));
      expect(picked, PartnerSort.topRated);
      await tester.tap(find.text('Terdekat'));
      expect(picked, PartnerSort.nearest);
      expect(tester.takeException(), isNull);
    });

    testWidgets('sibuk: ketukan tidak memanggil onChanged', (tester) async {
      var called = false;
      await pump(tester, busy: true, onChanged: (_) => called = true);
      await tester.tap(find.text('Terdekat'));
      expect(called, isFalse);
      expect(tester.takeException(), isNull);
    });

    testWidgets('kontras chip lolos di mode terang DAN gelap',
        (tester) async {
      for (final mode in [ThemeMode.light, ThemeMode.dark]) {
        await tester.pumpWidget(
          MaterialApp(
            theme: ThemeData.light(),
            darkTheme: ThemeData.dark(),
            themeMode: mode,
            home: const Scaffold(
              body: PartnerSortControl(
                sort: PartnerSort.topRated,
                onChanged: _noop,
              ),
            ),
          ),
        );
        await tester.pump();
        // Warna label chip diwariskan lewat DefaultTextStyle oleh
        // ChoiceChip (labelStyle), bukan style Text itu sendiri.
        Color labelColor(String text) => DefaultTextStyle.of(
              tester.element(find.text(text)),
            ).style.color!;
        expect(labelColor('Rating Tertinggi'), Colors.white);
        expect(
          _contrast(Colors.white, SewaanColors.emerald),
          greaterThan(4.5),
        );
        expect(labelColor('Termurah'), SewaanColors.onLight);
        expect(
          _contrast(SewaanColors.onLight, SewaanColors.mintLight),
          greaterThan(4.5),
        );
      }
    });
  });

  group('PartnerDistanceLabel (Phase 33)', () {
    testWidgets('menampilkan jarak + "(perkiraan)"', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: PartnerDistanceLabel(distanceKm: 0.8),
          ),
        ),
      );
      await tester.pump();
      expect(
        find.text('±800 m dari kamu (perkiraan)'),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    });
  });

  group('dependensi Phase 33 sudah ada di cloud', () {
    test('RPC nearest_partners (migrasi 0011) mengembalikan distance_km',
        () {
      final sql = readMigration('0011_nearest_partners.sql');
      expect(sql, contains('nearest_partners'));
      expect(sql, contains('distance_km'));
      expect(sql, contains('security definer'));
    });
  });
}

void _noop(PartnerSort _) {}
