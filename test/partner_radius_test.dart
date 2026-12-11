import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sewaan/core/partner_radius.dart';
import 'package:sewaan/data/models/partner.dart';
import 'package:sewaan/data/models/service.dart';
import 'package:sewaan/features/partner/partner_radius_control.dart';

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
  double? radiusKm,
}) =>
    PartnerService(
      id: id,
      partnerId: 'p-$id',
      serviceId: 's1',
      price: 100000,
      partner: Partner(
        profileId: 'p-$id',
        displayName: 'Mitra $id',
        maxServiceRadiusKm: radiusKm,
      ),
    );

void main() {
  group('filterOffersByRadius (Phase 34)', () {
    test('tanpa radius -> selalu tampil', () {
      final offers = [_offer(id: 'a')];
      final result = filterOffersByRadius(
        offers,
        distancesKm: {'p-a': 50.0},
      );
      expect(result.visible.map((o) => o.id).toList(), ['a']);
      expect(result.hiddenCount, 0);
    });

    test('dalam radius tampil; batas (= radius) tampil; luar sembunyi', () {
      final offers = [
        _offer(id: 'a', radiusKm: 3),
        _offer(id: 'b', radiusKm: 3),
        _offer(id: 'c', radiusKm: 3),
      ];
      final result = filterOffersByRadius(
        offers,
        distancesKm: {'p-a': 2.5, 'p-b': 3.0, 'p-c': 3.1},
      );
      expect(result.visible.map((o) => o.id).toList(), ['a', 'b']);
      expect(result.hiddenCount, 1);
    });

    test('jarak tidak diketahui -> tampil (jangan menghukum mitra)', () {
      final offers = [_offer(id: 'a', radiusKm: 1)];
      final result = filterOffersByRadius(offers, distancesKm: {});
      expect(result.visible.map((o) => o.id).toList(), ['a']);
      expect(result.hiddenCount, 0);
    });

    test('tanpa peta jarak -> semua tampil', () {
      final offers = [
        _offer(id: 'a', radiusKm: 1),
        _offer(id: 'b', radiusKm: 2),
      ];
      final result = filterOffersByRadius(offers);
      expect(result.visible.length, 2);
      expect(result.hiddenCount, 0);
    });

    test('daftar kosong tetap kosong', () {
      final result = filterOffersByRadius([], distancesKm: {'p-a': 1.0});
      expect(result.visible, isEmpty);
      expect(result.hiddenCount, 0);
    });
  });

  group('Label + pilihan radius (Phase 34)', () {
    test('null -> "Tanpa batas", angka -> "N km"', () {
      expect(partnerRadiusLabel(null), 'Tanpa batas');
      expect(partnerRadiusLabel(3), '3 km');
      expect(partnerRadiusLabel(10), '10 km');
    });

    test('pilihan: tanpa batas + 1/2/3/5/10 km', () {
      expect(partnerRadiusOptions, [null, 1, 2, 3, 5, 10]);
    });
  });

  group('Partner.maxServiceRadiusKm (Phase 34)', () {
    test('terbaca dari JSON view; null bila tidak ada', () {
      final withRadius = Partner.fromJson({
        'id': 'p1',
        'display_name': 'Mitra A',
        'max_service_radius_km': 3,
      });
      expect(withRadius.maxServiceRadiusKm, 3.0);
      final withoutRadius = Partner.fromJson({
        'id': 'p2',
        'display_name': 'Mitra B',
      });
      expect(withoutRadius.maxServiceRadiusKm, isNull);
    });
  });

  group('PartnerRadiusControl (Phase 34)', () {
    testWidgets('memilih 3 km memanggil onChanged(3.0)', (tester) async {
      double? picked = -1;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: PartnerRadiusControl(
              value: null,
              onChanged: (v) => picked = v,
            ),
          ),
        ),
      );
      await tester.pump();
      expect(find.text('Radius Layanan'), findsOneWidget);
      expect(find.text('Tanpa batas'), findsOneWidget);
      await tester.tap(find.byType(DropdownButtonFormField<double?>));
      await tester.pumpAndSettle();
      await tester.tap(find.text('3 km').last);
      await tester.pump();
      expect(picked, 3.0);
      expect(tester.takeException(), isNull);
    });

    testWidgets('memilih Tanpa batas memanggil onChanged(null)',
        (tester) async {
      double? picked = -1;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: PartnerRadiusControl(
              value: 3,
              onChanged: (v) => picked = v,
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.tap(find.byType(DropdownButtonFormField<double?>));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Tanpa batas').last);
      await tester.pump();
      expect(picked, isNull);
      expect(tester.takeException(), isNull);
    });

    testWidgets('tidak overflow di layar 360px; kontras terang + gelap',
        (tester) async {
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      for (final mode in [ThemeMode.light, ThemeMode.dark]) {
        await tester.pumpWidget(
          MaterialApp(
            theme: ThemeData.light(),
            darkTheme: ThemeData.dark(),
            themeMode: mode,
            home: const Scaffold(
              body: PartnerRadiusControl(
                value: null,
                onChanged: _noop,
              ),
            ),
          ),
        );
        await tester.pump();
        expect(find.text('Radius Layanan'), findsOneWidget);
        // Warna teks penjelasan (diwariskan tema) vs latar Scaffold.
        final textColor = DefaultTextStyle.of(
          tester.element(find.textContaining('Jarak maksimal orderan')),
        ).style.color!;
        final bg = Theme.of(
          tester.element(find.byType(Scaffold)),
        ).scaffoldBackgroundColor;
        expect(_contrast(textColor, bg), greaterThan(4.5));
        expect(tester.takeException(), isNull);
      }
    });
  });

  group('migrasi 0030: kolom radius layanan (Phase 34)', () {
    late String sql;

    setUpAll(() {
      sql = readMigration('0030_partner_service_radius.sql');
    });

    test('kolom baru + CHECK 0 < radius <= 100 km', () {
      expect(sql, contains('max_service_radius_km numeric'));
      expect(sql, contains('max_service_radius_km > 0'));
      expect(sql, contains('max_service_radius_km <= 100'));
    });

    test('view publik dibuat ulang dengan kolom radius + grant', () {
      expect(sql, contains('create or replace view'));
      expect(sql, contains('partner_profiles_public'));
      // Kolom baru HARUS paling akhir (setelah created_at): Postgres
      // menolak CREATE OR REPLACE VIEW yang menggeser kolom lama —
      // percobaan pertama (kolom di tengah) gagal di cloud 11 Des
      // 08:23 WIB dengan "cannot change name of view column
      // lat_public to max_service_radius_km".
      expect(sql, contains('created_at,\n  max_service_radius_km'));
      expect(sql, contains('security_barrier'));
      expect(sql, contains('grant select on public.partner_profiles_public'));
    });

    test('tidak ada perubahan policy/guard di migrasi ini', () {
      expect(sql, isNot(contains('create policy')));
      // Nama guard hanya disebut di komentar penjelas — fungsinya
      // TIDAK didefinisikan ulang di sini.
      expect(sql, isNot(contains('create trigger')));
      expect(sql, isNot(contains('create or replace function')));
      // Guard 0002 tidak menyebut kolom ini — mitra memang boleh
      // mengubahnya lewat policy update barisnya sendiri.
      final sql0002 = readMigration('0002_rls.sql');
      expect(sql0002, isNot(contains('max_service_radius_km')));
    });
  });
}

void _noop(double? _) {}
