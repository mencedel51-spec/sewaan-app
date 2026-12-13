// SEWAAN - Partner rating card (used on partner & service detail pages).
//
// Shows the partner's reviews (reviews table) and a WhatsApp button to
// the partner (Rp0 chat - no in-app chat is built). The number comes
// from the partner's user profile (users.phone); when there is no
// number, the button honestly says so and opens nothing. Numbers are
// never invented.

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../core/result.dart';
import '../chat/chat_service.dart';
import '../../data/repositories/review_repository.dart';

class PartnerRatingCard extends StatefulWidget {
  final String partnerId;
  final String? partnerUserId;
  const PartnerRatingCard({
    super.key,
    required this.partnerId,
    this.partnerUserId,
  });

  @override
  State<PartnerRatingCard> createState() => _PartnerRatingCardState();
}

class _PartnerRatingCardState extends State<PartnerRatingCard> {
  bool _showAll = false;

  String _tanggalIndonesia(String? raw) {
    final dt = DateTime.tryParse(raw ?? '')?.toLocal();
    if (dt == null) return '';
    const bulan = [
      'Januari', 'Februari', 'Maret', 'April', 'Mei', 'Juni',
      'Juli', 'Agustus', 'September', 'Oktober', 'November',
      'Desember',
    ];
    return '${dt.day} ${bulan[dt.month - 1]} ${dt.year}';
  }
  late Future<Result<List<Map<String, dynamic>>>> _reviews;

  @override
  void initState() {
    super.initState();
    _reviews = ReviewRepository().reviewsForPartner(widget.partnerId);
  }

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Ulasan mitra',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 8),
            FutureBuilder<Result<List<Map<String, dynamic>>>>(
              future: _reviews,
              builder: (context, snap) {
                if (snap.connectionState == ConnectionState.waiting) {
                  return const Padding(
                    padding: EdgeInsets.all(8),
                    child: Center(child: CircularProgressIndicator()),
                  );
                }
                final result = snap.data;
                if (result is Fail<List<Map<String, dynamic>>>) {
                  return Text(result.message);
                }
                final rows =
                    (result as Ok<List<Map<String, dynamic>>>?)?.value ?? [];
                if (rows.isEmpty) {
                  return const Text(
                    'Belum ada ulasan untuk mitra ini. Ulasan muncul di sini setelah ada pesanan selesai yang dinilai pelanggan.',
                  );
                }
                var sum = 0;
                for (final r in rows) {
                  sum += (r['rating'] as num?)?.toInt() ?? 0;
                }
                final avg = sum / rows.length;
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Gaya ojol: bintang besar + angka rating +
                    // jumlah ulasan ringkas.
                    Row(
                      children: [
                        const Icon(
                          Icons.star,
                          color: Colors.amber,
                          size: 32,
                        ),
                        const SizedBox(width: 6),
                        Text(
                          avg.toStringAsFixed(1),
                          style: Theme.of(context)
                              .textTheme
                              .headlineMedium
                              ?.copyWith(fontWeight: FontWeight.bold),
                        ),
                        const SizedBox(width: 8),
                        Text('${rows.length} ulasan'),
                      ],
                    ),
                    const SizedBox(height: 8),
                    for (final r in (_showAll ? rows : rows.take(2)))
                      Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                for (var i = 0; i < 5; i++)
                                  Icon(
                                    i < ((r['rating'] as num?)?.toInt() ?? 0)
                                        ? Icons.star
                                        : Icons.star_border,
                                    size: 16,
                                    color: Colors.amber,
                                  ),
                              ],
                            ),
                            if ((r['comment'] as String?)?.isNotEmpty == true)
                              Text((r['comment'] as String?) ?? ''),
                            Text(
                              _tanggalIndonesia(
                                r['created_at'] as String?,
                              ),
                              style: TextStyle(
                                color: Theme.of(context)
                                    .colorScheme
                                    .onSurfaceVariant,
                                fontSize: 12,
                              ),
                            ),
                          ],
                        ),
                      ),
                    if (rows.length > 2)
                      TextButton(
                        onPressed: () =>
                            setState(() => _showAll = !_showAll),
                        child: Text(
                          _showAll
                              ? 'Tutup ulasan'
                              : 'Lihat semua ulasan (${rows.length})',
                        ),
                      ),
                  ],
                );
              },
            ),
            const SizedBox(height: 12),
            // Chat in-app (0009_chat.sql): menggantikan chat WhatsApp mitra.
            // Nomor WhatsApp mitra tidak lagi dipakai/ditampilkan.
            FilledButton.icon(
              icon: const Icon(Icons.chat),
              label: const Text('Chat Mitra'),
              onPressed: () async {
                try {
                  final conversationId =
                      await ChatService.openPartnerConversationForPartner(
                        widget.partnerId,
                      );
                  if (!context.mounted) return;
                  context.push('/customer/chat/mitra/$conversationId');
                } catch (e) {
                  if (!context.mounted) return;
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(content: Text('Chat mitra belum bisa dibuka: $e')),
                  );
                }
              },
            ),
          ],
        ),
      ),
    );
  }
}
