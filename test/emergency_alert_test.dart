import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sewaan/core/emergency_alert.dart';
import 'package:sewaan/features/admin/admin_emergency_alerts_page.dart';
import 'package:sewaan/features/partner/emergency_button.dart';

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

Map<String, dynamic> _alert({
  String status = 'active',
  double? lat = -6.1234,
  double? lng = 106.5678,
  String? bookingCode = 'SWN-20261211-0011',
  String? note,
}) =>
    {
      'id': 'a1',
      'partner_id': 'p1',
      'booking_id': bookingCode == null ? null : 'b1',
      'lat': lat,
      'lng': lng,
      'status': status,
      'created_at': '2026-12-11T01:30:00Z',
      'resolved_at': status == 'resolved' ? '2026-12-11T02:00:00Z' : null,
      'resolution_note': note,
      'partner_profiles': {'display_name': 'Kang Urut'},
      'bookings': bookingCode == null ? null : {'booking_code': bookingCode},
    };

void main() {
  group('Helper murni darurat (Phase 35)', () {
    test('maps URL + label status + format waktu', () {
      expect(
        emergencyMapsUrl(-6.1234, 106.5678),
        'https://maps.google.com/?q=-6.1234,106.5678',
      );
      expect(emergencyAlertStatusLabel('active'), 'AKTIF');
      expect(emergencyAlertStatusLabel('resolved'), 'Selesai');
      // Format: "11 Des HH:MM" (jam mengikuti zona waktu perangkat).
      final text = emergencyAlertTimeText('2026-12-11T01:30:00Z');
      expect(text, matches(RegExp(r'^11 Des \d{2}:\d{2}$')));
      expect(emergencyAlertTimeText('bukan-tanggal'), 'bukan-tanggal');
    });

    test('teks konfirmasi menyebut admin + bukan layanan darurat resmi', () {
      expect(emergencyConfirmText, contains('Admin SEWAAN'));
      expect(emergencyConfirmText, contains('110/112'));
    });
  });

  group('EmergencyButton (Phase 35)', () {
    Future<void> pump(
      WidgetTester tester, {
      bool busy = false,
      VoidCallback? onPressed,
    }) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: EmergencyButton(
              onPressed: onPressed ?? () {},
              busy: busy,
            ),
          ),
        ),
      );
      await tester.pump();
    }

    testWidgets('ketukan memanggil onPressed; sibuk menonaktifkan',
        (tester) async {
      var called = false;
      await pump(tester, onPressed: () => called = true);
      expect(find.text('DARURAT — Butuh Bantuan'), findsOneWidget);
      await tester.tap(find.byType(EmergencyButton));
      expect(called, isTrue);
      await pump(tester, busy: true, onPressed: () => called = true);
      called = false;
      await tester.tap(find.byType(EmergencyButton));
      expect(called, isFalse);
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('kontras tombol merah lolos (putih di merah gelap)',
        (tester) async {
      expect(_contrast(Colors.white, Colors.red.shade700), greaterThan(4.5));
      await pump(tester);
      final button = tester.widget<FilledButton>(find.byType(FilledButton));
      final style = button.style!;
      final bg = style.backgroundColor!.resolve({});
      expect(_contrast(Colors.white, bg!), greaterThan(4.5));
    });
  });

  group('ActiveEmergencyBanner (Phase 35)', () {
    testWidgets('tampil + Batalkan memanggil onCancel; kontras lolos',
        (tester) async {
      var cancelled = false;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ActiveEmergencyBanner(
              sinceText: '11 Des 08:30',
              onCancel: () => cancelled = true,
            ),
          ),
        ),
      );
      await tester.pump();
      expect(
        find.text('Peringatan darurat AKTIF sejak 11 Des 08:30'),
        findsOneWidget,
      );
      await tester.tap(find.text('Batalkan peringatan'));
      expect(cancelled, isTrue);
      expect(
        _contrast(Colors.red.shade900, Colors.red.shade50),
        greaterThan(4.5),
      );
      expect(tester.takeException(), isNull);
    });
  });

  group('EmergencyAlertCard (Phase 35)', () {
    Future<void> pump(
      WidgetTester tester,
      Map<String, dynamic> alert, {
      Map<String, dynamic>? live,
      void Function(String)? onOpenMaps,
      VoidCallback? onResolve,
    }) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: EmergencyAlertCard(
              alert: alert,
              liveLocation: live,
              onOpenMaps: onOpenMaps ?? (_) {},
              onResolve: onResolve,
            ),
          ),
        ),
      );
      await tester.pump();
    }

    testWidgets('aktif: nama + AKTIF + Maps + Tandai selesai', (tester) async {
      var mapsUrl = '';
      var resolved = false;
      await pump(
        tester,
        _alert(),
        onOpenMaps: (url) => mapsUrl = url,
        onResolve: () => resolved = true,
      );
      expect(find.text('Kang Urut'), findsOneWidget);
      expect(find.text('AKTIF'), findsOneWidget);
      expect(find.text('Pesanan: SWN-20261211-0011'), findsOneWidget);
      expect(find.text('Lokasi saat ditekan: -6.1234, 106.5678'), findsOneWidget);
      await tester.tap(find.text('Buka di Maps'));
      expect(mapsUrl, 'https://maps.google.com/?q=-6.1234,106.5678');
      await tester.tap(find.text('Tandai selesai'));
      expect(resolved, isTrue);
      expect(tester.takeException(), isNull);
    });

    testWidgets('selesai: tanpa tombol, ada catatan', (tester) async {
      await pump(tester, _alert(status: 'resolved', note: 'Sudah dihubungi.'));
      expect(find.text('Selesai'), findsOneWidget);
      expect(find.textContaining('Sudah dihubungi.'), findsOneWidget);
      expect(find.text('Tandai selesai'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('tanpa lokasi: jujur + tanpa tombol Maps', (tester) async {
      await pump(tester, _alert(lat: null, lng: null, bookingCode: null));
      expect(
        find.text('Lokasi tidak diketahui (GPS tidak didapat).'),
        findsOneWidget,
      );
      expect(find.text('Buka di Maps'), findsNothing);
      expect(find.text('Pesanan:'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('lokasi live: baris + tombol Maps kedua', (tester) async {
      var mapsUrl = '';
      await pump(
        tester,
        _alert(),
        live: {
          'lat': -6.13,
          'lng': 106.57,
          'recorded_at': '2026-12-11T01:35:00Z',
        },
        onOpenMaps: (url) => mapsUrl = url,
      );
      expect(find.textContaining('Lokasi live terbaru'), findsOneWidget);
      await tester.tap(find.text('Buka lokasi live di Maps'));
      expect(mapsUrl, 'https://maps.google.com/?q=-6.13,106.57');
      expect(tester.takeException(), isNull);
    });
  });

  group('migrasi 0031: peringatan darurat (Phase 35)', () {
    late String sql;

    setUpAll(() {
      sql = readMigration('0031_partner_emergency_alerts.sql');
    });

    test('tabel + kolom + CHECK status/lokasi', () {
      expect(sql, contains('create table public.partner_emergency_alerts'));
      expect(sql, contains('partner_id uuid not null'));
      expect(sql, contains('booking_id uuid references'));
      expect(sql, contains("status in ('active', 'resolved')"));
      expect(sql, contains('lat between -90 and 90'));
      expect(sql, contains('lng between -180 and 180'));
      expect(sql, contains('resolution_note text'));
    });

    test('RLS: mitra hanya miliknya, admin semua; tanpa delete', () {
      expect(sql, contains('enable row level security'));
      expect(sql, contains('partner_emergency_alerts_select'));
      expect(sql, contains('partner_emergency_alerts_insert'));
      expect(sql, contains('partner_emergency_alerts_update'));
      expect(sql, contains('grant select, insert, update'));
      expect(sql, isNot(contains('for delete')));
      expect(sql, isNot(contains('partner_emergency_alerts_delete')));
    });

    test('trigger definer beri tahu semua admin lewat notify_user', () {
      expect(sql, contains('security definer'));
      expect(sql, contains("set search_path = ''"));
      expect(sql, contains('partner_emergency_alerts_notify_admins'));
      expect(sql, contains("where u.role = 'admin'"));
      expect(sql, contains('notify_user('));
      expect(sql, contains("'DARURAT: Mitra butuh bantuan'"));
      expect(sql, contains("'emergency'"));
      expect(sql, contains('maps.google.com/?q='));
    });
  });
}
