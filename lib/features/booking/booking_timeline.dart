// SEWAAN - Order status timeline + order actions (detail pesanan).
//
// Timeline steps - Diterima, Berangkat, Selesai - are read from
// booking_status_history (migration 0001/0003), so the timeline only
// shows steps the state machine actually recorded. The action buttons
// below it are the consumer entry points for: rating (only when
// completed), chat in-app ke mitra (0009_chat.sql, menggantikan WhatsApp),
// complaint, and the emergency SIMULATION.

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../core/result.dart';
import '../chat/chat_service.dart';
import '../../data/models/booking.dart';
import '../../data/repositories/partner_repository.dart';

const List<(String, String)> _timelineSteps = [
  ('accepted', 'Diterima'),
  ('on_the_way', 'Berangkat'),
  ('completed', 'Selesai'),
];

/// Alasan (note) dari baris riwayat TERAKHIR dengan to_status yang
/// diminta, atau null bila tidak ada / notenya kosong. Dipakai detail
/// pesanan untuk menampilkan alasan pembatalan/penolakan (Phase 28):
/// alasan penolakan pembayaran admin sampai ke sini lewat
/// transition_booking ('Pembayaran ditolak admin: <alasan>').
String? latestNoteForStatus(
  List<Map<String, dynamic>> history,
  String status,
) {
  String? note;
  for (final h in history) {
    if ((h['to_status'] as String?) != status) continue;
    final n = (h['note'] as String?)?.trim();
    if (n != null && n.isNotEmpty) note = n;
  }
  return note;
}

class BookingTimeline extends StatelessWidget {
  final String bookingId;
  final String currentStatus;
  const BookingTimeline({
    super.key,
    required this.bookingId,
    required this.currentStatus,
  });

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<Result<List<Map<String, dynamic>>>>(
      future: PartnerRepository().statusHistory(bookingId),
      builder: (context, snap) {
        if (snap.connectionState == ConnectionState.waiting) {
          return const Padding(
            padding: EdgeInsets.all(8),
            child: LinearProgressIndicator(),
          );
        }
        final result = snap.data;
        final history = result is Ok<List<Map<String, dynamic>>>
            ? result.value
            : <Map<String, dynamic>>[];
        final reached = <String, String?>{};
        for (final h in history) {
          reached[h['to_status'] as String? ?? ''] = h['created_at'] as String?;
        }
        // Phase 28: alasan pembatalan/penolakan dari baris riwayat
        // terakhir status akhir (mis. 'Pembayaran ditolak admin:
        // <alasan>' dari RPC 0027/0028).
        final endNote = (currentStatus == 'cancelled' ||
                currentStatus == 'rejected')
            ? latestNoteForStatus(history, currentStatus)
            : null;
        if (currentStatus == 'completed') reached['completed'] ??= null;
        if (currentStatus == 'on_the_way' || currentStatus == 'in_progress') {
          reached['on_the_way'] ??= null;
        }
        if (currentStatus != 'pending') reached['accepted'] ??= null;
        final order = [
          'pending',
          'accepted',
          'on_the_way',
          'in_progress',
          'completed',
        ];
        final currentIndex = order.indexOf(currentStatus);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Status pesanan',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 8),
            for (var i = 0; i < _timelineSteps.length; i++)
              _step(
                context,
                label: _timelineSteps[i].$2,
                done: reached.containsKey(_timelineSteps[i].$1),
                active:
                    currentIndex >= 0 &&
                    order.indexOf(_timelineSteps[i].$1) == currentIndex,
                time: reached[_timelineSteps[i].$1],
                last: i == _timelineSteps.length - 1,
              ),
            if (currentStatus == 'cancelled' || currentStatus == 'rejected')
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  currentStatus == 'cancelled'
                      ? 'Pesanan dibatalkan.'
                      : 'Pesanan ditolak mitra.',
                  style: const TextStyle(color: Colors.red),
                ),
              ),
            if (endNote != null)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(
                  'Alasan: $endNote',
                  style: const TextStyle(color: Colors.red),
                ),
              ),
            if (currentStatus == 'disputed')
              const Padding(
                padding: EdgeInsets.only(top: 8),
                child: Text(
                  'Pesanan ini sedang dalam sengketa (pengaduan).',
                  style: TextStyle(color: Colors.orange),
                ),
              ),
            if (history.isEmpty)
              const Padding(
                padding: EdgeInsets.only(top: 8),
                child: Text(
                  'Riwayat status belum tercatat (pesanan masih baru / riwayat belum ada di cloud).',
                  style: TextStyle(color: Colors.grey),
                ),
              ),
          ],
        );
      },
    );
  }

  Widget _step(
    BuildContext context, {
    required String label,
    required bool done,
    required bool active,
    String? time,
    required bool last,
  }) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Column(
          children: [
            Icon(
              done ? Icons.check_circle : Icons.radio_button_unchecked,
              color: done ? Colors.green : Colors.grey,
            ),
            if (!last)
              Container(width: 2, height: 24, color: Colors.grey.shade300),
          ],
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: TextStyle(
                    fontWeight: active ? FontWeight.bold : FontWeight.normal,
                  ),
                ),
                if (time != null)
                  Text(
                    time,
                    style: const TextStyle(color: Colors.grey, fontSize: 12),
                  ),
                const SizedBox(height: 12),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

/// Action buttons shown on the booking detail page.
class BookingActions extends StatelessWidget {
  final Booking booking;
  const BookingActions({super.key, required this.booking});

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        if (booking.status == 'completed')
          FilledButton.icon(
            icon: const Icon(Icons.star),
            label: const Text('Beri rating'),
            onPressed: () => context.push('/customer/ulasan/${booking.id}'),
          ),
        // Chat in-app (0009_chat.sql): menggantikan chat WhatsApp mitra.
        // Nomor WhatsApp mitra tidak lagi dipakai/ditampilkan.
        OutlinedButton.icon(
          icon: const Icon(Icons.chat),
          label: const Text('Chat Mitra'),
          onPressed: () async {
            try {
              final conversationId =
                  await ChatService.openPartnerConversationForBooking(
                    booking.id,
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
        OutlinedButton.icon(
          icon: const Icon(Icons.report),
          label: const Text('Laporkan mitra'),
          onPressed: () =>
              context.push('/customer/pengaduan?bookingId=${booking.id}'),
        ),
        FilledButton.icon(
          style: FilledButton.styleFrom(backgroundColor: Colors.red),
          icon: const Icon(Icons.warning),
          label: const Text('DARURAT (SIMULASI)'),
          onPressed: () =>
              context.push('/customer/darurat?bookingId=${booking.id}'),
        ),
      ],
    );
  }
}
