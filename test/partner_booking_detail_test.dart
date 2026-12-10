import 'package:flutter_test/flutter_test.dart';
import 'package:sewaan/data/models/booking.dart';
import 'package:sewaan/features/partner/partner_booking_detail_page.dart';

Booking _sampleBooking({String partnerId = 'partner-1'}) => Booking(
  id: 'booking-1',
  bookingCode: 'SWN-20261210-0001',
  customerId: 'customer-1',
  partnerId: partnerId,
  partnerServiceId: 'ps-1',
  addressSnapshot: 'Gang Melati No. 12',
  landmark: 'Sebelah warung Bu Ani',
  scheduledAt: DateTime.utc(2026, 12, 10, 2, 0),
  status: 'pending',
  servicePrice: 75000,
  serviceFee: 0,
  totalPrice: 75000,
  commissionAmount: 0,
  partnerAmount: 75000,
  quantity: 1,
  paymentMethod: 'cash',
  notes: null,
  createdAt: DateTime.utc(2026, 12, 10, 1, 0),
);

void main() {
  group('partnerBookingDetailRoute', () {
    test('mengarah ke /partner/pesanan/:id', () {
      expect(
        partnerBookingDetailRoute('abc-123'),
        '/partner/pesanan/abc-123',
      );
    });

    test('tidak pernah ke rute lama yang tidak ada', () {
      final route = partnerBookingDetailRoute('abc-123');
      expect(route.startsWith('/booking/'), isFalse);
      expect(route, isNot(startsWith('/pesanan/')));
    });
  });

  group('isOwnPartnerBooking', () {
    test('true bila partner_id sama', () {
      expect(isOwnPartnerBooking(_sampleBooking(), 'partner-1'), isTrue);
    });

    test('false bila pesanan milik mitra lain', () {
      expect(isOwnPartnerBooking(_sampleBooking(), 'partner-2'), isFalse);
      expect(
        isOwnPartnerBooking(
          _sampleBooking(partnerId: 'partner-2'),
          'partner-1',
        ),
        isFalse,
      );
    });
  });
}
