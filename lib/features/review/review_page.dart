// SEWAAN — Halaman beri penilaian (scaffold; logika penuh Phase 5).
// Aturan: satu rating per booking, hanya pelanggan pemilik booking
// yang sudah 'completed', 1-5 bintang + komentar opsional.
import 'package:flutter/material.dart';
import '../../data/models/booking.dart';
import '../../widgets/primary_button.dart';

class ReviewPage extends StatefulWidget {
  const ReviewPage({super.key, required this.booking});
  final Booking booking;

  @override
  State<ReviewPage> createState() => _ReviewPageState();
}

class _ReviewPageState extends State<ReviewPage> {
  int _rating = 5;
  final _comment = TextEditingController();

  @override
  void dispose() {
    _comment.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Beri Penilaian')),
      body: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Pesanan ${widget.booking.bookingCode}',
                style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
            const SizedBox(height: 16),
            const Text('Bagaimana pelayanan mitranya?'),
            Row(
              children: List.generate(5, (index) {
                final star = index + 1;
                return IconButton(
                  icon: Icon(
                    star <= _rating ? Icons.star : Icons.star_border,
                    size: 36,
                    color: const Color(0xFFB7791F),
                  ),
                  onPressed: () => setState(() => _rating = star),
                );
              }),
            ),
            TextField(
              controller: _comment,
              maxLines: 3,
              decoration: const InputDecoration(
                labelText: 'Komentar (opsional)',
                hintText: 'Ceritakan pengalaman Anda...',
              ),
            ),
            const Spacer(),
            PrimaryButton(
              label: 'Kirim Penilaian',
              // TODO Phase 5: INSERT reviews (RLS: booking completed miliknya).
              onPressed: () {},
              icon: Icons.send,
            ),
          ],
        ),
      ),
    );
  }
}
