import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sewaan/app/theme.dart';
import 'package:sewaan/features/partner/incoming_order_page.dart';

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

const _data = IncomingOrderData(
  bookingId: 'booking-1',
  code: 'SWN-20261211-0011',
  serviceName: 'Urut/Pijit',
  customerName: 'Riki',
  address: 'Gang Assalam, Sewan',
  landmark: 'dekat musala',
  totalLabel: 'Rp75.000',
  distanceLabel: '0,8 km',
);

Future<void> _pumpCard(
  WidgetTester tester, {
  IncomingOrderData data = _data,
  int remainingSeconds = 25,
  String? busyAction,
  Widget? customerInfo,
  VoidCallback? onAccept,
  VoidCallback? onReject,
  VoidCallback? onOpenDetail,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(
          child: IncomingOrderCard(
            data: data,
            remainingSeconds: remainingSeconds,
            busyAction: busyAction,
            customerInfo: customerInfo,
            onAccept: onAccept ?? () {},
            onReject: onReject ?? () {},
            onOpenDetail: onOpenDetail ?? () {},
          ),
        ),
      ),
    ),
  );
  // Satu frame cukup: kartu statis, dan pumpAndSettle tidak pernah
  // selesai bila spinner (CircularProgressIndicator) sedang berputar.
  await tester.pump();
}

void main() {
  group('Kartu pesanan masuk ojol (Phase 31)', () {
    testWidgets('menampilkan layanan, harga, pelanggan, alamat, jarak',
        (tester) async {
      await _pumpCard(tester);
      expect(find.text('Layanan: Urut/Pijit'), findsOneWidget);
      expect(find.text('Rp75.000'), findsOneWidget);
      expect(find.textContaining('Riki'), findsOneWidget);
      expect(
        find.textContaining('Gang Assalam, Sewan (dekat musala)'),
        findsOneWidget,
      );
      expect(find.textContaining('0,8 km'), findsOneWidget);
      expect(find.text('ORDERAN BARU'), findsOneWidget);
      expect(find.text('Sisa 25 detik'), findsOneWidget);
      expect(find.text('TOLAK'), findsOneWidget);
      expect(find.text('TERIMA'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('chip jarak disembunyikan bila jarak tidak diketahui',
        (tester) async {
      await _pumpCard(
        tester,
        data: const IncomingOrderData(
          bookingId: 'booking-1',
          code: 'SWN-20261211-0011',
          serviceName: 'Urut/Pijit',
          customerName: 'Riki',
          address: 'Gang Assalam, Sewan',
          totalLabel: 'Rp75.000',
        ),
      );
      expect(find.textContaining('Jarak:'), findsNothing);
      expect(find.text('Layanan: Urut/Pijit'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('alamat tanpa patokan tampil apa adanya', (tester) async {
      const data = IncomingOrderData(
        bookingId: 'booking-1',
        code: 'SWN-20261211-0011',
        serviceName: 'Cuci Motor',
        customerName: 'Riki',
        address: 'Gang Assalam, Sewan',
        totalLabel: 'Rp25.000',
      );
      expect(data.addressLabel, 'Gang Assalam, Sewan');
      await _pumpCard(tester, data: data);
      expect(find.textContaining('Gang Assalam, Sewan'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('ketuk TERIMA / TOLAK / detail memanggil callback',
        (tester) async {
      var accepted = 0;
      var rejected = 0;
      var opened = 0;
      await _pumpCard(
        tester,
        onAccept: () => accepted++,
        onReject: () => rejected++,
        onOpenDetail: () => opened++,
      );
      await tester.tap(find.text('TERIMA'));
      await tester.tap(find.text('TOLAK'));
      await tester.tap(find.text('Lihat detail lengkap'));
      expect(accepted, 1);
      expect(rejected, 1);
      expect(opened, 1);
    });

    testWidgets('saat sibuk, tombol dinonaktifkan + spinner tampil',
        (tester) async {
      var accepted = 0;
      var rejected = 0;
      await _pumpCard(
        tester,
        busyAction: 'accepted',
        onAccept: () => accepted++,
        onReject: () => rejected++,
      );
      // Saat TERIMA sedang berjalan, label TERIMA diganti spinner —
      // ketuk TOLAK (juga nonaktif) tidak memanggil callback.
      expect(find.text('TERIMA'), findsNothing);
      await tester.tap(find.text('TOLAK'), warnIfMissed: false);
      expect(accepted, 0);
      expect(rejected, 0);
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('hitung mundur 0 tampil tanpa error', (tester) async {
      await _pumpCard(tester, remainingSeconds: 0);
      // Build 68: 0 tidak lagi diam membingungkan; teks jujur tampil.
      expect(
        find.textContaining('Waktu bunyi selesai'),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('slot info pelanggan tampil DI ATAS tombol TOLAK/TERIMA',
        (tester) async {
      await _pumpCard(
        tester,
        customerInfo: const Text('INFO-PELANGGAN-SLOT'),
      );
      expect(find.text('INFO-PELANGGAN-SLOT'), findsOneWidget);
      // Slot berada di antara kartu hijau dan tombol: posisinya di
      // atas tombol TERIMA dan di bawah harga besar.
      final slotY = tester.getTopLeft(find.text('INFO-PELANGGAN-SLOT')).dy;
      final terimaY = tester.getTopLeft(find.text('TERIMA')).dy;
      final priceY = tester.getTopLeft(find.text('Rp75.000')).dy;
      expect(slotY, lessThan(terimaY));
      expect(slotY, greaterThan(priceY));
      expect(tester.takeException(), isNull);
    });

    test('kontras kartu hijau + tombol lolos (>= 4.5)', () {
      // Teks putih di atas kartu emerald.
      expect(_contrast(Colors.white, SewaanColors.emerald), greaterThan(4.5));
      // Teks putih di atas tombol TOLAK (abu-abu gelap).
      expect(
        _contrast(Colors.white, Colors.grey.shade700),
        greaterThan(4.5),
      );
      // Teks putih di atas tombol TERIMA (emerald).
      expect(_contrast(Colors.white, SewaanColors.emerald), greaterThan(4.5));
      // Teks putih di atas chip (emerald + putih 12%).
      final chip = Color.alphaBlend(
        Colors.white.withValues(alpha: 0.12),
        SewaanColors.emerald,
      );
      expect(_contrast(Colors.white, chip), greaterThan(4.5));
      // Keterangan kecil putih-85% di atas kartu emerald.
      final muted = Color.alphaBlend(
        Colors.white.withValues(alpha: 0.85),
        SewaanColors.emerald,
      );
      expect(_contrast(muted, SewaanColors.emerald), greaterThan(4.5));
    });

    test('rute pesanan masuk terbentuk benar', () {
      expect(
        incomingOrderRoute('abc-123'),
        '/partner/pesanan-masuk/abc-123',
      );
    });
  });
}
