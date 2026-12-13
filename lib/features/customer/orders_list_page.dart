import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../core/date_format.dart';
import '../../core/customer_order_notifier.dart';
import '../../core/money.dart';
import '../../core/result.dart';
import '../../core/sewa_label.dart';
import '../../data/models/booking.dart';
import '../../data/repositories/booking_repository.dart';
import '../../data/repositories/partner_repository.dart';
import '../../data/repositories/review_repository.dart';
import '../../data/repositories/service_repository.dart';
import '../../widgets/loading.dart';
import '../booking/booking_detail_page.dart';
import '../review/rating_reminder.dart';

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

  /// Phase 20: pesanan yang sedang diingatkan penilaiannya (kartu di
  /// atas daftar). Sekali ditampilkan, tidak muncul lagi (sudah
  /// ditandai terkirim di RatingReminderStore).
  Booking? _reminderBooking;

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
        // Phase 28: alasan pembatalan/penolakan untuk pesanan yang
        // dibatalkan/ditolak — satu query batch. Gagal memuat alasan
        // tidak boleh menggagalkan daftar pesanan.
        var reasons = const <String, String>{};
        final endedIds = value
            .where((b) => b.status == 'cancelled' || b.status == 'rejected')
            .map((b) => b.id)
            .toList();
        if (endedIds.isNotEmpty) {
          final notes = await PartnerRepository().latestStatusNotes(
            endedIds,
          );
          if (notes.isOk) reasons = notes.value ?? {};
        }
        unawaited(_maybeRemind(value));
        return _Loaded(
          bookings: value,
          serviceNames: names,
          cancelReasons: reasons,
        );
      case Fail(:final message):
        throw Exception(message);
    }
  }

  /// Phase 20: bila ada pesanan selesai >= 24 jam yang belum dinilai
  /// dan belum pernah diingatkan, kirim SATU pengingat lembut
  /// (notifikasi + kartu) untuk SATU pesanan — yang paling lama
  /// selesai. Tandai terkirim SEBELUM menampilkan, supaya tidak
  /// pernah diulang.
  Future<void> _maybeRemind(List<Booking> bookings) async {
    final now = DateTime.now();
    final sent = await RatingReminderStore.load();
    final candidates = bookings
        .where(
          (b) =>
              b.status == 'completed' &&
              ratingReminderDue(
                completedAt: b.completedAt,
                hasReview: false,
                reminderSent: sent.contains(b.id),
                now: now,
              ),
        )
        .toList()
      ..sort(
        (a, b) => (a.completedAt ?? now).compareTo(b.completedAt ?? now),
      );
    final reviews = ReviewRepository();
    for (final booking in candidates) {
      final existing = await reviews.myReviewForBooking(booking.id);
      if (existing.value != null) continue; // sudah dinilai
      await RatingReminderStore.markSent(booking.id);
      await CustomerOrderNotifier.instance.showRatingReminder(
        code: booking.bookingCode,
      );
      if (!mounted) return;
      setState(() {
        _reminderBooking = booking;
      });
      return; // satu pengingat per kunjungan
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
            child: Column(
              children: [
                if (_reminderBooking != null)
                  _RatingReminderCard(
                    booking: _reminderBooking!,
                    serviceName:
                        loaded.serviceNames[_reminderBooking!.partnerServiceId],
                    onRate: () {
                      final booking = _reminderBooking!;
                      setState(() {
                        _reminderBooking = null;
                      });
                      context.push('/customer/ulasan/${booking.id}');
                    },
                    onDismiss: () => setState(() {
                      _reminderBooking = null;
                    }),
                  ),
                Expanded(
                  child: ListView.builder(
                    padding: const EdgeInsets.all(16),
                    itemCount: loaded.bookings.length,
                    itemBuilder: (context, index) {
                      final booking = loaded.bookings[index];
                      final rawName =
                          loaded.serviceNames[booking.partnerServiceId];
                      final title = rawName == null
                          ? 'Pesanan ${booking.bookingCode}'
                          : sewaLabel(rawName);
                      // Phase 28: alasan pembatalan/penolakan terlihat
                      // langsung di daftar (bukan hanya di detail).
                      final reason =
                          loaded.cancelReasons[booking.id];
                      return Card(
                        child: ListTile(
                          title: Text(
                            title,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                          subtitle: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                '${booking.bookingCode} \u00b7 ${formatJadwalIndonesia(booking.scheduledAt)}'
                                '${reason == null ? '' : '\nAlasan: $reason'}',
                              ),
                              if (booking.status == 'completed')
                                TextButton.icon(
                                  icon: const Icon(Icons.replay, size: 18),
                                  label: const Text('Pesan Lagi'),
                                  onPressed: () => context.push(
                                    '/customer/checkout/${booking.partnerServiceId}',
                                  ),
                                ),
                            ],
                          ),
                          isThreeLine: reason != null,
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
                              builder: (_) =>
                                  BookingDetailPage(booking: booking),
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}

class _Loaded {
  const _Loaded({
    required this.bookings,
    required this.serviceNames,
    this.cancelReasons = const {},
  });
  final List<Booking> bookings;
  final Map<String, String> serviceNames;

  /// Alasan pembatalan/penolakan (note riwayat terakhir) per pesanan
  /// yang dibatalkan/ditolak (Phase 28).
  final Map<String, String> cancelReasons;
}

/// Kartu pengingat penilaian (Phase 20): satu kali per pesanan, lembut.
/// "Nanti" hanya menutup kartu kunjungan ini — pengingat sudah ditandai
/// terkirim dan tidak akan muncul lagi.
class _RatingReminderCard extends StatelessWidget {
  const _RatingReminderCard({
    required this.booking,
    required this.serviceName,
    required this.onRate,
    required this.onDismiss,
  });

  final Booking booking;
  final String? serviceName;
  final VoidCallback onRate;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    final title = serviceName == null
        ? 'Pesanan ${booking.bookingCode}'
        : sewaLabel(serviceName!);
    return Card(
      margin: const EdgeInsets.fromLTRB(16, 16, 16, 0),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.star_rate, color: Colors.amber),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    ratingReminderTitle(booking.bookingCode),
                    style: const TextStyle(fontWeight: FontWeight.bold),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(ratingReminderBody(booking.bookingCode)),
            Text(title, style: const TextStyle(color: Colors.black54)),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                TextButton(
                  onPressed: onDismiss,
                  child: const Text('Nanti'),
                ),
                FilledButton(
                  onPressed: onRate,
                  child: const Text('Beri Penilaian'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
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
