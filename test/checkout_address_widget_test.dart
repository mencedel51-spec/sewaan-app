// Phase 36 — Reproduksi bypass alamat dengan BUILD SAAT INI
// (widget test, bukan teori).
//
// Temuan uji live Riki 11 Des 2026: Riki SENGAJA mengosongkan kolom
// alamat lalu pesan — pesanan 0013 lolos dengan snapshot "" (0012
// lolos dengan "p", 0014 dengan ""). Test ini memompa halaman
// Checkout ASLI dengan repository palsu dan membuktikan apakah form
// build saat ini menahan alamat kosong/pendek atau tidak.
//
// Repository di-inject lewat konstruktor CheckoutPage (hanya untuk
// test; pemakaian normal memakai repository asli).
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sewaan/app/theme.dart';
import 'package:sewaan/core/result.dart';
import 'package:sewaan/data/models/booking.dart';
import 'package:sewaan/data/models/saved_address.dart';
import 'package:sewaan/data/models/service.dart';
import 'package:sewaan/data/repositories/address_repository.dart';
import 'package:sewaan/data/repositories/booking_repository.dart';
import 'package:sewaan/data/repositories/service_repository.dart';
import 'package:sewaan/features/customer/checkout_page.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

const _offer = PartnerService(
  id: 'ps-1',
  partnerId: 'partner-1',
  serviceId: 'svc-1',
  price: 75000,
  service: Service(
    id: 'svc-1',
    categoryId: 'cat-1',
    name: 'Urut/Pijit',
    slug: 'urut-pijit',
    basePrice: 100000,
    unitText: 'per jam',
  ),
);

class _FakeServices extends ServiceRepository {
  @override
  Future<Result<PartnerService>> partnerServiceById(
    String partnerServiceId,
  ) async =>
      const Ok(_offer);
}

class _FakeAddresses extends AddressRepository {
  @override
  Future<Result<List<SavedAddress>>> listForUser(String userId) async =>
      const Ok(<SavedAddress>[]);
}

class _FakeBookings extends BookingRepository {
  int createCalls = 0;
  String? lastAddress;

  @override
  Future<Result<Booking>> createBooking({
    required String partnerServiceId,
    required String address,
    required DateTime scheduledAt,
    String? notes,
    String? landmark,
    String? addressId,
    double? latitude,
    double? longitude,
    String? housePhotoUrl,
    String paymentMethod = 'cash',
    int quantity = 1,
  }) async {
    createCalls++;
    lastAddress = address;
    return const Fail('fake-gagal (seharusnya tidak sampai ke sini bila '
        'validasi menahan)');
  }
}

Future<void> _pumpCheckout(
  WidgetTester tester,
  _FakeBookings bookings, {
  ThemeData? theme,
}) async {
  // Viewport tinggi supaya ListView membangun SEMUA anak (termasuk
  // tombol "Buat Pesanan" di bawah) tanpa scroll — ListView membangun
  // anak di luar viewport secara malas.
  tester.view.physicalSize = const Size(800, 3000);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  await tester.pumpWidget(
    MaterialApp(
      theme: theme,
      home: CheckoutPage(
        partnerServiceId: 'ps-1',
        serviceRepository: _FakeServices(),
        bookingRepository: bookings,
        addressRepository: _FakeAddresses(),
        // Gerbang nomor HP (build 68) dilewati di test alamat ini.
        phoneChecker: () async => true,
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  setUpAll(() async {
    // Supabase dummy supaya SewaanSupabase.userId tidak melempar
    // (tanpa sesi -> null; tidak ada query jaringan yang jalan
    // karena semua repository dipalsukan).
    SharedPreferences.setMockInitialValues({});
    await Supabase.initialize(
      url: 'https://dummy.supabase.co',
      anonKey: 'dummy-anon-key',
    );
  });

  group('CheckoutPage: alamat kosong / pendek (Phase 36, temuan 2)', () {
    testWidgets('alamat KOSONG -> ditahan, createBooking TIDAK dipanggil',
        (tester) async {
      final bookings = _FakeBookings();
      await _pumpCheckout(tester, bookings);
      expect(find.text('Alamat pengerjaan'), findsOneWidget);
      await tester.pump();
      await tester.tap(find.text('Buat Pesanan'));
      await tester.pumpAndSettle();
      expect(
        find.text('Tulis alamat lengkap (minimal 10 karakter).'),
        findsOneWidget,
      );
      expect(bookings.createCalls, 0);
    });

    testWidgets('alamat "p" (1 huruf, seperti 0012) -> ditahan',
        (tester) async {
      final bookings = _FakeBookings();
      await _pumpCheckout(tester, bookings);
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Alamat pengerjaan'),
        'p',
      );
      await tester.pump();
      await tester.pump();
      await tester.tap(find.text('Buat Pesanan'));
      await tester.pumpAndSettle();
      expect(
        find.text('Tulis alamat lengkap (minimal 10 karakter).'),
        findsOneWidget,
      );
      expect(bookings.createCalls, 0);
    });

    testWidgets('alamat 9 karakter -> ditahan (batas 10)', (tester) async {
      final bookings = _FakeBookings();
      await _pumpCheckout(tester, bookings);
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Alamat pengerjaan'),
        '123456789',
      );
      await tester.pump();
      await tester.pump();
      await tester.tap(find.text('Buat Pesanan'));
      await tester.pumpAndSettle();
      expect(
        find.text('Tulis alamat lengkap (minimal 10 karakter).'),
        findsOneWidget,
      );
      expect(bookings.createCalls, 0);
    });

    testWidgets(
        'pin belum terkonfirmasi -> tombol Ya ini rumah saya tampil '
        '(temuan live Riki 22:23 WIB)', (tester) async {
      final bookings = _FakeBookings();
      await _pumpCheckout(tester, bookings);
      // Ketuk peta picker pertama untuk menandai pin.
      final maps = find.byType(FlutterMap);
      expect(maps, findsWidgets);
      final mapCenter = tester.getCenter(maps.first);
      await tester.tapAt(mapCenter + const Offset(-60, -40));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('Konfirmasi pin lokasi'), findsOneWidget);
      // Tombol ada di atas DAN di bawah peta konfirmasi.
      expect(find.text('Ya, ini rumah saya'), findsNWidgets(2));
      expect(find.text('Hapus pin'), findsNWidgets(2));
      // Ketuk tombol pertama -> terkonfirmasi.
      await tester.ensureVisible(find.text('Ya, ini rumah saya').first);
      await tester.tap(find.text('Ya, ini rumah saya').first);
      await tester.pump();
      expect(
        find.textContaining('Pin lokasi terkonfirmasi'),
        findsOneWidget,
      );
    });

    for (final dark in [false, true]) {
      testWidgets(
          'tombol konfirmasi pin kontras + tinggi nyata '
          '(mode ${dark ? 'gelap' : 'terang'}, bug live 12 Des 02:08)',
          (tester) async {
        final bookings = _FakeBookings();
        await _pumpCheckout(
          tester,
          bookings,
          theme: dark ? SewaanTheme.dark : SewaanTheme.light,
        );
        final maps = find.byType(FlutterMap);
        final mapCenter = tester.getCenter(maps.first);
        await tester.tapAt(mapCenter + const Offset(-60, -40));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
        final buttonFinder = find.widgetWithText(
          FilledButton,
          'Ya, ini rumah saya',
        );
        expect(buttonFinder, findsNWidgets(2));
        final button = tester.widget<FilledButton>(buttonFinder.first);
        final bg = button.style?.backgroundColor?.resolve(<WidgetState>{});
        final fg = button.style?.foregroundColor?.resolve(<WidgetState>{});
        expect(bg, const Color(0xFF006B4F));
        expect(fg, Colors.white);
        // Kontras putih di atas Emerald harus lolos WCAG AA.
        expect(
          (bg!.computeLuminance() + 0.05) /
              (Colors.white.computeLuminance() + 0.05),
          lessThan(1 / 4.5),
        );
        expect(tester.getSize(buttonFinder.first).height, greaterThanOrEqualTo(56));
      });
    }

    testWidgets('alamat valid -> lolos validasi, createBooking dipanggil',
        (tester) async {
      final bookings = _FakeBookings();
      await _pumpCheckout(tester, bookings);
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Alamat pengerjaan'),
        'Jl. Melati No. 12, Sewan',
      );
      await tester.pump();
      await tester.pump();
      await tester.tap(find.text('Buat Pesanan'));
      await tester.pumpAndSettle();
      expect(
        find.text('Tulis alamat lengkap (minimal 10 karakter).'),
        findsNothing,
      );
      expect(bookings.createCalls, 1);
      expect(bookings.lastAddress, 'Jl. Melati No. 12, Sewan');
    });
  });
}
