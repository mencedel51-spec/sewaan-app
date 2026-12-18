// SEWAAN - Rating & ulasan (after a completed booking).
//
// Replaces the Phase 5 stub (its submit button was a TODO). The
// customer picks 1-5 stars and writes a short review; the row goes to
// the reviews table (one per booking). RLS only allows it when the
// booking belongs to the caller and is 'completed'. The partner's
// rating_avg / rating_count on partner_profiles is maintained by a
// database trigger, and the reviews are shown on the partner/service
// detail pages.

import '../../core/supabase_client.dart';
import 'package:flutter/material.dart';

import '../../core/result.dart';
import '../../data/models/booking.dart';
import '../../data/repositories/booking_repository.dart';
import '../../data/repositories/review_repository.dart';

class ReviewPage extends StatefulWidget {
  final String bookingId;
  const ReviewPage({super.key, required this.bookingId});

  @override
  State<ReviewPage> createState() => _ReviewPageState();
}

class _ReviewPageState extends State<ReviewPage> {
  final _repo = ReviewRepository();
  final _comment = TextEditingController();
  late Future<Result<Booking>> _booking;
  int _rating = 5;
  int _tip = 0;
  bool _busy = false;
  String? _error;
  String? _sent;

  @override
  void initState() {
    super.initState();
    _booking = BookingRepository().getBookingById(widget.bookingId);
    // Bila halaman dibuka ulang setelah penilaian terkirim, tampilkan
    // status terkirim (bukan formulir kosong yang bisa dikirim dua kali).
    _repo.myReviewForBooking(widget.bookingId).then((result) {
      if (!mounted) return;
      final existing = result.value;
      if (existing == null) return;
      setState(() {
        _rating = (existing['rating'] as num?)?.toInt() ?? 5;
        _comment.text = (existing['comment'] as String?) ?? '';
        _sent =
            'Penilaian Anda untuk pesanan ini sudah terkirim. Terima kasih!';
      });
    });
  }

  @override
  void dispose() {
    _comment.dispose();
    super.dispose();
  }

  Future<void> _submit(Booking booking) async {
    if (_busy || _sent != null) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    // Cek dulu apakah ulasan sudah ada: jangan insert dua kali bila
    // penilaian sudah terkirim di sesi sebelumnya.
    final existing = await _repo.myReviewForBooking(booking.id);
    if (!mounted) return;
    if (existing.value != null) {
      setState(() {
        _busy = false;
        _sent =
            'Penilaian Anda untuk pesanan ini sudah terkirim. Terima kasih!';
      });
      return;
    }
    final r = await _repo.submitReview(
      bookingId: booking.id,
      partnerId: booking.partnerId,
      rating: _rating,
      comment: _comment.text,
    );
    if (!mounted) return;
    setState(() => _busy = false);
    if (r is Fail<String>) {
      setState(() => _error = r.message);
      return;
    }
    if (_tip > 0) {
      try {
        await SewaanSupabase.client
            .from('bookings')
            .update({'tip_amount': _tip})
            .eq('id', booking.id);
      } catch (_) {}
    }
    if (!mounted) return;
    setState(() => _sent = 'Terima kasih! Penilaian Anda terkirim.');
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Beri Penilaian')),
      body: FutureBuilder<Result<Booking>>(
        future: _booking,
        builder: (context, snap) {
          if (snap.connectionState == ConnectionState.waiting) {
            return const Center(child: CircularProgressIndicator());
          }
          final result = snap.data;
          if (snap.hasError || result == null || result is Fail<Booking>) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Text(
                      'Pesanan belum bisa dimuat. Periksa internet Anda, lalu coba lagi.',
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 12),
                    FilledButton(
                      onPressed: () {
                        final future = BookingRepository()
                            .getBookingById(widget.bookingId);
                        setState(() => _booking = future);
                      },
                      child: const Text('Coba Lagi'),
                    ),
                  ],
                ),
              ),
            );
          }
          final booking = (result as Ok<Booking>).value;
          return _form(booking);
        },
      ),
    );
  }

  Widget _form(Booking booking) {
    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        Text(
          'Pesanan ${booking.bookingCode}',
          style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 16),
        const Text('Bagaimana pelayanan mitranya?'),
        const SizedBox(height: 8),
        Row(
          children: List.generate(5, (index) {
            final filled = index < _rating;
            return IconButton(
              icon: Icon(
                filled ? Icons.star : Icons.star_border,
                color: Colors.amber,
                size: 36,
              ),
              onPressed: _busy || _sent != null
                  ? null
                  : () => setState(() => _rating = index + 1),
            );
          }),
        ),
        const SizedBox(height: 8),
        TextField(
          controller: _comment,
          enabled: !_busy && _sent == null,
          maxLines: 3,
          decoration: const InputDecoration(
            labelText: 'Ulasan singkat (opsional)',
            hintText: 'Contoh: kerja rapi dan tepat waktu.',
          ),
        ),
        if (_error != null) ...[
          const SizedBox(height: 8),
          Text(_error!, style: const TextStyle(color: Colors.red)),
        ],
        if (_sent != null) ...[
          const SizedBox(height: 8),
          Text(_sent!, style: const TextStyle(color: Colors.green)),
        ],
        const SizedBox(height: 16),
        FilledButton.icon(
          icon: const Icon(Icons.send),
          label: const Text('Kirim Penilaian'),
          onPressed: _busy || _sent != null ? null : () => _submit(booking),
        ),
        const SizedBox(height: 8),
        Text(
          'Penilaian hanya bisa dikirim untuk pesanan yang sudah selesai, dan hanya sekali per pesanan.',
          style: TextStyle(
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          ),
        ),
      ],
    );
  }
}
