// Detail pesanan pelanggan bisa digulir (Phase 27).
//
// Cacat yang ditutup: halaman memakai Column biasa tanpa scroll +
// Spacer() di bawah. Di HP layar kecil, isinya lebih tinggi dari
// viewport — tombol "Batalkan Pesanan" terdorong keluar layar dan
// tidak bisa dicapai (laporan Riki 11 Des 03:30 WIB: "sudah mentok").
// Test ini memompa halaman di viewport kecil (360x640 logis, seperti
// HP 720p) dan memastikan tombol Batalkan bisa digulir sampai terlihat
// penuh — tanpa mengetuknya (ketuk akan memanggil repository asli).
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sewaan/data/models/booking.dart';
import 'package:sewaan/features/booking/booking_detail_page.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

// Supabase.initialize memakai SharedPreferences (tidak ada implementasi
// plugin di widget test) — jawab getAll dengan map kosong.
void _mockSharedPreferences() {
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .setMockMethodCallHandler(
    const MethodChannel('plugins.flutter.io/shared_preferences'),
    (MethodCall call) async {
      if (call.method == 'getAll') return <String, Object>{};
      return null;
    },
  );
}

Booking _pendingBooking() => Booking(
      id: 'test-booking-id',
      bookingCode: 'SWN-TEST-0001',
      customerId: 'test-customer-id',
      partnerId: 'test-partner-id',
      partnerServiceId: 'test-service-id',
      addressSnapshot: 'Jl. Sewan No. 1, Neglasari, Tangerang',
      scheduledAt: DateTime(2026, 12, 11, 9),
      status: 'pending',
      servicePrice: 75000,
      serviceFee: 0,
      totalPrice: 75000,
      commissionAmount: 0,
      partnerAmount: 75000,
      quantity: 1,
      paymentMethod: 'cash',
      createdAt: DateTime(2026, 12, 11, 8),
    );

void main() {
  // LiveTrackingSection membuat LiveLocationService saat state dibuat,
  // dan konstruktornya menyentuh Supabase.instance — jadi Supabase
  // harus diinisialisasi dulu (kredensial dummy; tidak ada panggilan
  // jaringan saat init, dan test tidak mengetuk tombol apa pun).
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    _mockSharedPreferences();
    await Supabase.initialize(
      url: 'https://example.supabase.co',
      anonKey: 'dummy-anon-key-for-widget-test',
    );
  });

  group('BookingDetailPage bisa digulir (Phase 27)', () {
    testWidgets('tombol Batalkan Pesanan tercapai di layar kecil',
        (tester) async {
      // Viewport kecil: 720x1280 fisik @2x = 360x640 logis.
      tester.view.physicalSize = const Size(720, 1280);
      tester.view.devicePixelRatio = 2.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        MaterialApp(home: BookingDetailPage(booking: _pendingBooking())),
      );
      await tester.pumpAndSettle();

      final cancel = find.text('Batalkan Pesanan');
      expect(cancel, findsOneWidget);

      // Gulir sampai tombol terlihat penuh di dalam viewport.
      await tester.scrollUntilVisible(cancel, 100);
      await tester.pumpAndSettle();

      final viewSize = tester.view.physicalSize / tester.view.devicePixelRatio;
      final rect = tester.getRect(cancel);
      expect(rect.top, greaterThanOrEqualTo(0));
      expect(rect.bottom, lessThanOrEqualTo(viewSize.height));
      expect(cancel.hitTestable(), findsOneWidget);
    });

    testWidgets('halaman memakai SingleChildScrollView (bukan Column kaku)',
        (tester) async {
      await tester.pumpWidget(
        MaterialApp(home: BookingDetailPage(booking: _pendingBooking())),
      );
      await tester.pumpAndSettle();
      expect(find.byType(SingleChildScrollView), findsOneWidget);
    });
  });
}
