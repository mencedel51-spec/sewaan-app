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

import '../../core/date_format.dart';
import '../../core/result.dart';
import '../chat/chat_service.dart';
import '../../data/models/booking.dart';
import '../../data/repositories/partner_repository.dart';

const List<(String, String)> _timelineSteps = [
  ('accepted', 'Diterima'),
  ('on_the_way', 'Berangkat'),
  ('in_progress', 'Mulai kerja'),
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

class BookingTimeline extends StatefulWidget {
  final String bookingId;
  final String currentStatus;
  const BookingTimeline({
    super.key,
    required this.bookingId,
    required this.currentStatus,
  });

  @override
  State<BookingTimeline> createState() => _BookingTimelineState();
}

class _BookingTimelineState extends State<BookingTimeline> {
  late Future<Result<List<Map<String, dynamic>>>> _future;

  @override
  void initState() {
    super.initState();
    _future = PartnerRepository().statusHistory(widget.bookingId);
  }

  @override
  void didUpdateWidget(BookingTimeline oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.bookingId != widget.bookingId ||
        oldWidget.currentStatus != widget.currentStatus) {
      _future = PartnerRepository().statusHistory(widget.bookingId);
    }
  }

  void _retry() {
    setState(() {
      _future = PartnerRepository().statusHistory(widget.bookingId);
    });
  }

  @override
  Widget build(BuildContext context) {
    final currentStatus = widget.currentStatus;
    return FutureBuilder<Result<List<Map<String, dynamic>>>>(
      future: _future,
      builder: (context, snap) {
        if (snap.connectionState == ConnectionState.waiting) {
          return const Padding(
            padding: EdgeInsets.all(8),
            child: LinearProgressIndicator(),
          );
        }
        final result = snap.data;
        if (result is Fail<List<Map<String, dynamic>>>) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Status pesanan',
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(height: 8),
              Text(
                'Riwayat status belum bisa dimuat. ${result.message}',
                style: TextStyle(
                  color: Theme.of(context).colorScheme.error,
                ),
              ),
              const SizedBox(height: 8),
              OutlinedButton(
                onPressed: _retry,
                child: const Text('Coba lagi'),
              ),
            ],
          );
        }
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
        final order = [
          'pending',
          'accepted',
          'on_the_way',
          'in_progress',
          'completed',
        ];
        final currentIndex = order.indexOf(currentStatus);
        // Inferensi langkah hanya untuk status berjalan normal.
        // Pesanan ditolak/dibatalkan/sengketa TIDAK ditandai
        // "Diterima" kecuali riwayat benar-benar mencatatnya.
        if (currentIndex > 0) {
          for (final step in _timelineSteps) {
            if (order.indexOf(step.$1) <= currentIndex) {
              reached[step.$1] ??= null;
            }
          }
        }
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
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ),
            if (endNote != null)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(
                  'Alasan: $endNote',
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ),
            if (currentStatus == 'disputed')
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  'Pesanan ini sedang dalam sengketa (pengaduan).',
                  style: TextStyle(
                    color: Theme.of(context).colorScheme.error,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            if (history.isEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  'Riwayat status belum tercatat untuk pesanan ini.',
                  style: TextStyle(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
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
              color: done
                  ? Theme.of(context).colorScheme.primary
                  : Theme.of(context).colorScheme.onSurfaceVariant,
            ),
            if (!last)
              Container(
                width: 2,
                height: 24,
                color: Theme.of(context).colorScheme.outlineVariant,
              ),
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
                    formatJadwalDariIso(time),
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                      fontSize: 12,
                    ),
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
                const SnackBar(
                  content: Text(
                    'Chat mitra belum bisa dibuka. Coba lagi ya.',
                  ),
                ),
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
