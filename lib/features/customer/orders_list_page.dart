import 'package:flutter/material.dart';

import '../../core/money.dart';
import '../../core/result.dart';
import '../../core/sewa_label.dart';
import '../../data/models/booking.dart';
import '../../data/repositories/booking_repository.dart';
import '../../data/repositories/service_repository.dart';
import '../../widgets/loading.dart';
import '../booking/booking_detail_page.dart';

/// Phase 5: the customer's order list ("Pesanan" tab on the home page).
/// Each card shows the display-only "Sewa ..." service name, the booking
/// code, status, schedule and total. Tapping opens the existing
/// [BookingDetailPage].
class OrdersListPage extends StatefulWidget {
  const OrdersListPage({super.key});

  @override
  State<OrdersListPage> createState() => _OrdersListPageState();
}

class _OrdersListPageState extends State<OrdersListPage> {
  final _bookings = BookingRepository();
  final _services = ServiceRepository();
  late Future<_Loaded> _future;

  @override
  void initState() {
    super.initState();
    _future = _load();
  }

  Future<_Loaded> _load() async {
    final result = await _bookings.myBookingsAsCustomer();
    switch (result) {
      case Ok(:final value):
        final names = await _services.serviceNamesByPartnerServiceIds(
          value.map((b) => b.partnerServiceId).toList(),
        );
        return _Loaded(bookings: value, serviceNames: names);
      case Fail(:final message):
        throw Exception(message);
    }
  }

  Color _statusColor(String status) {
    switch (status) {
      case 'completed':
        return Colors.green;
      case 'cancelled':
      case 'disputed':
        return Colors.red;
      case 'pending':
        return Colors.orange;
      default:
        return Colors.blueGrey;
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Pesanan Saya')),
      body: FutureBuilder<_Loaded>(
        future: _future,
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) {
            return const SewaanLoading(message: 'Memuat pesanan...');
          }
          if (snapshot.hasError || !snapshot.hasData) {
            return SewaanErrorView(
              message: 'Ilok ga ada internet, cek dulu aya.',
              onRetry: () {
                final future = _load();
                setState(() {
                  _future = future;
                });
              },
            );
          }
          final loaded = snapshot.data!;
          if (loaded.bookings.isEmpty) {
            return const SewaanEmptyState(
              icon: Icons.receipt_long_outlined,
              title: 'Belum ada pesanan, ayu jiihh.. pesan sekarang!',
              subtitle: 'Pilih layanan di Beranda untuk membuat pesanan pertama Anda.',
            );
          }
          return RefreshIndicator(
            onRefresh: () async {
              final future = _load();
              setState(() {
                _future = future;
              });
            },
            child: ListView.builder(
              padding: const EdgeInsets.all(16),
              itemCount: loaded.bookings.length,
              itemBuilder: (context, index) {
                final booking = loaded.bookings[index];
                final rawName = loaded.serviceNames[booking.partnerServiceId];
                final title = rawName == null
                    ? 'Pesanan ${booking.bookingCode}'
                    : sewaLabel(rawName);
                return Card(
                  child: ListTile(
                    title: Text(
                      title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    subtitle: Text(
                      '${booking.bookingCode} \u00b7 ${booking.scheduledAt.day}/${booking.scheduledAt.month}/${booking.scheduledAt.year} ${booking.scheduledAt.hour.toString().padLeft(2, '0')}:${booking.scheduledAt.minute.toString().padLeft(2, '0')}',
                    ),
                    trailing: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Text(
                          booking.statusLabel,
                          style: TextStyle(
                            color: _statusColor(booking.status),
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        Text(formatRupiah(booking.totalPrice)),
                      ],
                    ),
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) => BookingDetailPage(booking: booking),
                      ),
                    ),
                  ),
                );
              },
            ),
          );
        },
      ),
    );
  }
}

class _Loaded {
  const _Loaded({required this.bookings, required this.serviceNames});
  final List<Booking> bookings;
  final Map<String, String> serviceNames;
}

/// Loads one booking by id, then shows the existing [BookingDetailPage].
/// Used by the `/customer/pesanan/:id` route.
class BookingDetailByIdPage extends StatefulWidget {
  const BookingDetailByIdPage({required this.bookingId, super.key});

  final String bookingId;

  @override
  State<BookingDetailByIdPage> createState() => _BookingDetailByIdPageState();
}

class _BookingDetailByIdPageState extends State<BookingDetailByIdPage> {
  final _bookings = BookingRepository();
  late Future<Result<Booking>> _future;

  @override
  void initState() {
    super.initState();
    _future = _bookings.getBookingById(widget.bookingId);
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<Result<Booking>>(
      future: _future,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return const Scaffold(
            body: SewaanLoading(message: 'Memuat pesanan...'),
          );
        }
        final result = snapshot.data;
        if (result == null) {
          return Scaffold(
            body: SewaanErrorView(
              message: 'Tidak bisa memuat pesanan.',
              onRetry: () {
                final future = _bookings.getBookingById(widget.bookingId);
                setState(() {
                  _future = future;
                });
              },
            ),
          );
        }
        switch (result) {
          case Ok(:final value):
            return BookingDetailPage(booking: value);
          case Fail(:final message):
            return Scaffold(
              body: SewaanErrorView(
                message: message,
                onRetry: () {
                  final future = _bookings.getBookingById(widget.bookingId);
                  setState(() {
                    _future = future;
                  });
                },
              ),
            );
        }
      },
    );
  }
}
