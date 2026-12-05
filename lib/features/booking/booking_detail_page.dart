// SEWAAN — Detail pesanan + lacak status (scaffold; logika penuh Phase 8).
// Status diubah HANYA lewat transition_booking() — tombol di sini
// memanggil BookingRepository.transition(), bukan update langsung.
import 'package:flutter/material.dart';
import '../../app/theme.dart';
import '../../core/errors.dart';
import '../../data/models/booking.dart';
import '../../data/repositories/booking_repository.dart';
import '../../widgets/loading.dart';
import '../../widgets/primary_button.dart';

class BookingDetailPage extends StatefulWidget {
  const BookingDetailPage({super.key, required this.booking});
  final Booking booking;

  @override
  State<BookingDetailPage> createState() => _BookingDetailPageState();
}

class _BookingDetailPageState extends State<BookingDetailPage> {
  late Booking _booking;
  bool _loading = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _booking = widget.booking;
  }

  Future<void> _transition(String toStatus, {String? note}) async {
    setState(() {
      _loading = true;
      _error = null;
    });
    final result = await BookingRepository().transition(
      bookingId: _booking.id,
      toStatus: toStatus,
      note: note,
    );
    if (!mounted) return;
    setState(() => _loading = false);
    if (result.isFail) {
      setState(() => _error = SewaanErrorMessages.from(result.message));
      return;
    }
    setState(() => _booking = result.value!);
  }

  @override
  Widget build(BuildContext context) {
    final color = SewaanColors.forBookingStatus(_booking.status);
    return Scaffold(
      appBar: AppBar(title: Text(_booking.bookingCode)),
      body: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
              decoration: BoxDecoration(
                color: color.withOpacity(0.12),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Text(
                _booking.statusLabel,
                style: TextStyle(color: color, fontWeight: FontWeight.bold, fontSize: 17),
              ),
            ),
            const SizedBox(height: 16),
            Text('Alamat: ${_booking.addressSnapshot}'),
            const SizedBox(height: 8),
            Text('Total: Rp${_booking.totalPrice}'),
            const SizedBox(height: 8),
            Text('Jadwal: ${_booking.scheduledAt.toLocal()}'),
            if (_error != null) ...[
              const SizedBox(height: 16),
              Text(_error!, style: const TextStyle(color: Colors.red)),
            ],
            const Spacer(),
            // Tombol aksi tampil sesuai status + peran (Phase 8 melengkapi).
            if (_booking.status == 'pending' || _booking.status == 'accepted')
              PrimaryButton(
                label: 'Batalkan Pesanan',
                onPressed: () => _transition('cancelled', note: 'Dibatalkan pelanggan'),
                isLoading: _loading,
              ),
          ],
        ),
      ),
    );
  }
}
