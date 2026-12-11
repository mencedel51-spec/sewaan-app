import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sewaan/app/theme.dart';
import 'package:sewaan/widgets/customer_info_card.dart';

String readMigration(String name) =>
    File('supabase/migrations/$name').readAsStringSync();

// Kontras (pola yang sama seperti contrast_guarantee_test.dart):
// rasio >= 4.5 untuk teks normal.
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

Future<void> _pump(
  WidgetTester tester,
  Widget card, {
  ThemeMode mode = ThemeMode.light,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      theme: ThemeData.light(),
      darkTheme: ThemeData.dark(),
      themeMode: mode,
      home: Scaffold(
        body: SingleChildScrollView(child: card),
      ),
    ),
  );
  await tester.pump();
}

void main() {
  group('Label jumlah pesanan selesai (Phase 32)', () {
    test('0 -> "Pelanggan baru", N>0 -> "N pesanan selesai"', () {
      expect(customerCompletedOrdersLabel(0), 'Pelanggan baru');
      expect(customerCompletedOrdersLabel(1), '1 pesanan selesai');
      expect(customerCompletedOrdersLabel(3), '3 pesanan selesai');
      expect(customerCompletedOrdersLabel(-1), 'Pelanggan baru');
    });
  });

  group('Kartu Info Pelanggan (Phase 32)', () {
    testWidgets('pelanggan mapan: nama + jumlah, tanpa chip baru',
        (tester) async {
      await _pump(
        tester,
        const CustomerInfoCard(
          customerName: 'Riki',
          completedCount: 3,
        ),
      );
      expect(find.text('Riki'), findsOneWidget);
      expect(find.text('3 pesanan selesai di SEWAAN.'), findsOneWidget);
      expect(find.text('Pelanggan baru'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('pelanggan baru: chip + keterangan belum ada pesanan',
        (tester) async {
      await _pump(
        tester,
        const CustomerInfoCard(
          customerName: 'Riki',
          completedCount: 0,
        ),
      );
      expect(find.text('Pelanggan baru'), findsOneWidget);
      expect(
        find.text('Belum ada pesanan selesai di SEWAAN.'),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('memuat: status jujur, tanpa angka palsu', (tester) async {
      await _pump(
        tester,
        const CustomerInfoCard(customerName: 'Riki'),
      );
      expect(find.text('Memuat info pelanggan…'), findsOneWidget);
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      expect(find.textContaining('pesanan selesai'), findsNothing);
      expect(find.text('Pelanggan baru'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('gagal: pesan jujur, tanpa angka palsu', (tester) async {
      await _pump(
        tester,
        const CustomerInfoCard(customerName: 'Riki', hasError: true),
      );
      expect(
        find.text('Info pelanggan belum bisa dimuat.'),
        findsOneWidget,
      );
      expect(find.textContaining('pesanan selesai'), findsNothing);
      expect(find.text('Pelanggan baru'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('nama panjang tidak overflow di layar 360px',
        (tester) async {
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await _pump(
        tester,
        const CustomerInfoCard(
          customerName: 'Riki Saputra Bin Ahmad Sejahtera Panjang',
          completedCount: 12,
        ),
      );
      expect(find.textContaining('Riki Saputra'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('kontras lolos di mode terang DAN gelap', (tester) async {
      for (final mode in [ThemeMode.light, ThemeMode.dark]) {
        await _pump(
          tester,
          const CustomerInfoCard(
            customerName: 'Riki',
            completedCount: 0,
          ),
          mode: mode,
        );
        // Warna yang benar-benar dirender (bukan asumsi).
        final card = tester.widget<Card>(find.byType(Card));
        expect(card.color, SewaanColors.mintLight);
        final name = tester.widget<Text>(find.text('Riki'));
        expect(name.style?.color, SewaanColors.onLight);
        expect(
          _contrast(SewaanColors.onLight, SewaanColors.mintLight),
          greaterThan(4.5),
        );
        final sub = tester.widget<Text>(
          find.text('Belum ada pesanan selesai di SEWAAN.'),
        );
        expect(sub.style?.color, SewaanColors.onLightSoft);
        expect(
          _contrast(SewaanColors.onLightSoft, SewaanColors.mintLight),
          greaterThan(4.5),
        );
        final chip = tester.widget<Text>(find.text('Pelanggan baru'));
        expect(chip.style?.color, SewaanColors.pendingOnLight);
        expect(
          _contrast(
            SewaanColors.pendingOnLight,
            Colors.amber.shade100,
          ),
          greaterThan(4.5),
        );
        // Ikon orang putih di lingkaran emerald.
        expect(
          _contrast(Colors.white, SewaanColors.emerald),
          greaterThan(4.5),
        );
      }
    });
  });

  group('migrasi 0029: RPC hitung pesanan selesai (Phase 32)', () {
    late String sql;

    setUpAll(() {
      sql = readMigration('0029_customer_completed_orders_count.sql');
    });

    test('SECURITY DEFINER + search_path dikunci', () {
      expect(sql, contains('security definer'));
      expect(sql, contains("set search_path = ''"));
    });

    test('menghitung HANYA pesanan completed pelanggan itu', () {
      expect(sql, contains("status = 'completed'"));
      expect(sql, contains('customer_id = p_customer_id'));
      expect(sql, contains('count(*)'));
    });

    test('guard privasi: mitra pelanggan itu / pelanggan / admin saja',
        () {
      expect(sql, contains('public.partner_profiles'));
      expect(sql, contains('public.is_admin()'));
      expect(sql, contains('auth.uid() = p_customer_id'));
      expect(sql, contains('tidak diizinkan melihat info pelanggan ini'));
    });

    test('hanya mengembalikan SATU angka; execute untuk authenticated',
        () {
      expect(sql, contains('returns integer'));
      expect(
        sql,
        contains(
          'grant execute on function '
          'public.customer_completed_orders_count(uuid)',
        ),
      );
      expect(sql, contains('to authenticated'));
    });

    test('tidak ada perubahan tabel / RLS di migrasi ini', () {
      expect(sql, isNot(contains('alter table')));
      expect(sql, isNot(contains('create policy')));
    });
  });
}
