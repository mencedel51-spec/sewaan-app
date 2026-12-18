// SEWAAN MITRA - Partner orders: accept and manage bookings.
//
// Status changes go ONLY through the transition_booking() RPC
// (migration 0003), which enforces the state machine and writes
// booking_status_history. The partner never updates bookings directly.
// Allowed partner moves: pending -> accepted / rejected,
// accepted -> on_the_way, on_the_way -> in_progress,
// in_progress -> completed. Cash stays unpaid/pending until the owner
// decides the cash-to-PAID rule (Q-a-Q-d) - this page does NOT mark
// cash as paid.

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../maps/live_location_service.dart';
import '../maps/partner_live_sharing_tile.dart';

import '../../core/date_format.dart';
import '../../core/money.dart';
import '../../core/partner_order_notifier.dart';
import '../../core/result.dart';
import '../../data/repositories/partner_repository.dart';
import '../booking/accept_gate.dart';
import '../booking/completion_page.dart';
import '../booking/order_help.dart';
import 'accept_gate_check.dart';
import 'reject_reason.dart';

const Map<String, String> bookingStatusLabels = {
  'pending': 'Baru',
  'accepted': 'Diterima',
  'rejected': 'Ditolak',
  'cancelled': 'Dibatalkan',
  'on_the_way': 'Berangkat',
  'in_progress': 'Dikerjakan',
  'completed': 'Selesai',
  'disputed': 'Sengketa',
};

class PartnerOrdersPage extends StatefulWidget {
  const PartnerOrdersPage({super.key});

  @override
  State<PartnerOrdersPage> createState() => _PartnerOrdersPageState();
}

class _PartnerOrdersPageState extends State<PartnerOrdersPage> {
  final _repo = PartnerRepository();
  String _filter = 'semua';
  late Future<Result<Map<String, dynamic>?>> _profile;
  Future<Result<List<Map<String, dynamic>>>>? _orders;
  String? _busyId;

  /// Phase 17 (gate Terima): bookingId -> waktu klaim bayar pelanggan.
  /// Entri ada bila baris payments ditemukan; nilai null = belum klaim.
  Map<String, DateTime?> _claims = {};

  /// Phase 28: bookingId -> alasan pembatalan/penolakan (note riwayat
  /// terakhir) untuk pesanan yang dibatalkan/ditolak.
  Map<String, String> _cancelReasons = {};

  @override
  void initState() {
    super.initState();
    _profile = _repo.myProfile();
  }

  /// Muat pesanan + klaim pembayaran untuk pesanan pending, supaya
  /// tombol Terima bisa digate di UI (database tetap penegak utama).
  /// Phase 28: sekaligus muat alasan pembatalan/penolakan untuk
  /// pesanan yang dibatalkan/ditolak.
  Future<Result<List<Map<String, dynamic>>>> _loadAndClaims(
    String partnerId,
  ) async {
    final orders = await _repo.myBookings(partnerId);
    if (orders is Ok<List<Map<String, dynamic>>>) {
      final pendingIds = orders.value
          .where((b) => b['status'] == 'pending')
          .map((b) => b['id'] as String)
          .toList();
      if (pendingIds.isNotEmpty) {
        final claims = await _repo.paymentClaims(pendingIds);
        if (claims.isOk && mounted) {
          setState(() => _claims = claims.value ?? {});
        }
      }
      final endedIds = orders.value
          .where((b) => b['status'] == 'cancelled' || b['status'] == 'rejected')
          .map((b) => b['id'] as String)
          .toList();
      if (endedIds.isNotEmpty) {
        final reasons = await _repo.latestStatusNotes(endedIds);
        if (reasons.isOk && mounted) {
          setState(() => _cancelReasons = reasons.value ?? {});
        }
      }
    }
    return orders;
  }

  Future<void> _load(String partnerId) async {
    final future = _loadAndClaims(partnerId);
    if (mounted) {
      setState(() {
        _orders = future;
      });
    }
    await future;
  }

  Future<void> _transition(
    Map<String, dynamic> booking,
    String toStatus, {
    String? note,
  }) async {
    if (_busyId != null) return;
    setState(() => _busyId = booking['id'] as String);
    // Gerbang bersama fail-closed sebelum Terima (build 68).
    if (toStatus == 'accepted') {
      final gateMessage = await checkPartnerAcceptGate(
        partnerId: booking['partner_id'] as String?,
      );
      if (!mounted) return;
      if (gateMessage != null) {
        setState(() => _busyId = null);
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(gateMessage)));
        return;
      }
    }
    final wasPending = booking['status'] == 'pending';
    final r = await _repo.transitionBooking(
      bookingId: booking['id'] as String,
      toStatus: toStatus,
      note: transitionNote(toStatus: toStatus, reason: note),
    );
    if (!mounted) return;
    if (r is Fail<void>) {
      setState(() => _busyId = null);
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(r.message)));
      return;
    }
    // Notifikasi berhenti permanen setelah mitra memilih.
    if (toStatus == 'accepted' ||
        toStatus == 'rejected' ||
        toStatus == 'cancelled') {
      await PartnerOrderNotifier.instance
          .cancelNewOrder(booking['id'] as String);
    }
    var extra = '';
    if (wasPending && (toStatus == 'rejected' || toStatus == 'cancelled')) {
      extra = ' ${await reassignAfterReject(booking['id'] as String)}';
    }
    if (!mounted) return;
    setState(() => _busyId = null);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          (toStatus == 'completed'
                  ? 'Pesanan selesai. Terima kasih!'
                  : 'Pesanan ${booking['booking_code']} -> '
                        '${bookingStatusLabels[toStatus] ?? toStatus}') +
              extra,
        ),
      ),
    );
    final profile = await _repo.myProfile();
    if (!mounted) return;
    if (profile is Ok<Map<String, dynamic>?> && profile.value != null) {
      await _load(profile.value!['id'] as String);
    }
  }

  /// Tolak dari DAFTAR Pesanan (Phase 25): WAJIB dialog alasan yang
  /// sama seperti di Detail. Dulu tombol ini langsung memanggil
  /// _transition tanpa bertanya, jadi yang tercatat hanya placeholder
  /// 'Mitra: rejected' (bukti live 11 Des 03:07 WIB). Batal di dialog
  /// = tidak ada transisi.
  Future<void> _reject(Map<String, dynamic> booking) async {
    final reason = await askRejectReason(
      context,
      categories: partnerCancelReasons,
      allowRescheduleProposal: true,
      fieldLabel: 'Keterangan tambahan (opsional)',
      hint: 'cth: ada pesanan lain di jam yang sama',
    );
    if (reason == null || !mounted) return;
    await _transition(booking, 'rejected', note: reason);
  }

  /// Pembatalan beralasan dari daftar (15 Des 2026): sama seperti
  /// Detail — wajib alasan terkunci, bentrok diverifikasi sistem.
  Future<void> _cancel(Map<String, dynamic> booking) async {
    final reason = await askRejectReason(
      context,
      title: 'Batalkan pesanan',
      description:
          'Pelanggan diberi tahu alasan ini. Alasan jadwal bentrok '
          'diperiksa sistem: terbukti bentrok tidak kena sanksi, '
          'tidak terbukti ditinjau admin.',
      categories: partnerCancelReasons,
      allowRescheduleProposal: true,
      fieldLabel: 'Keterangan tambahan (opsional)',
      hint: 'cth: ada pesanan lain di jam yang sama',
      confirmLabel: 'Batalkan Pesanan',
    );
    if (reason == null || !mounted) return;
    await _transition(booking, 'cancelled', note: reason);
  }

  /// Selesai wajib bukti foto + tanda tangan (15 Des 2026).
  Future<void> _complete(Map<String, dynamic> booking) async {
    final done = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => CompletionPage(bookingId: booking['id'] as String),
      ),
    );
    if (done == true && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Pesanan selesai. Terima kasih!')),
      );
      final profile = await _repo.myProfile();
      if (!mounted) return;
      if (profile is Ok<Map<String, dynamic>?> && profile.value != null) {
        await _load(profile.value!['id'] as String);
      }
    }
  }

  /// Lampirkan bukti untuk pesanan yang sudah selesai (build 68).
  Future<void> _attachProof(Map<String, dynamic> booking) async {
    final done = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => CompletionPage(
          bookingId: booking['id'] as String,
          attachOnly: true,
        ),
      ),
    );
    if (done == true && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Bukti penyelesaian tersimpan.')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Pesanan')),
      body: FutureBuilder<Result<Map<String, dynamic>?>>(
        future: _profile,
        builder: (context, snap) {
          if (snap.connectionState == ConnectionState.waiting) {
            return const Center(child: CircularProgressIndicator());
          }
          final result = snap.data;
          if (result is Fail<Map<String, dynamic>?>) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(result.message, textAlign: TextAlign.center),
                    const SizedBox(height: 12),
                    FilledButton(
                      onPressed: () =>
                          setState(() => _profile = _repo.myProfile()),
                      child: const Text('Coba lagi'),
                    ),
                  ],
                ),
              ),
            );
          }
          final profile = (result as Ok<Map<String, dynamic>?>?)?.value;
          if (profile == null) {
            return const Center(
              child: Padding(
                padding: EdgeInsets.all(24),
                child: Text(
                  'Anda belum terdaftar sebagai mitra. '
                  'Daftar dulu di Beranda Mitra.',
                  textAlign: TextAlign.center,
                ),
              ),
            );
          }
          _orders ??= _loadAndClaims(profile['id'] as String);
          return _ordersView(
            profile['id'] as String,
            profile['is_online'] == true,
          );
        },
      ),
    );
  }

  Widget _ordersView(String partnerId, bool isOnline) {
    const filters = [
      'semua',
      'pending',
      'accepted',
      'on_the_way',
      'in_progress',
      'completed',
      'rejected',
      'cancelled',
    ];
    return Column(
      children: [
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          child: Row(
            children: [
              for (final f in filters)
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: ChoiceChip(
                    label: Text(
                      f == 'semua' ? 'Semua' : bookingStatusLabels[f] ?? f,
                    ),
                    selected: _filter == f,
                    onSelected: (_) => setState(() => _filter = f),
                  ),
                ),
            ],
          ),
        ),
        Expanded(
          child: FutureBuilder<Result<List<Map<String, dynamic>>>>(
            future: _orders,
            builder: (context, snap) {
              if (snap.connectionState == ConnectionState.waiting) {
                return const Center(child: CircularProgressIndicator());
              }
              final result = snap.data;
              if (result is Fail<List<Map<String, dynamic>>>) {
                return Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          'Pesanan belum bisa dimuat. ${result.message}',
                          textAlign: TextAlign.center,
                        ),
                        const SizedBox(height: 12),
                        FilledButton(
                          onPressed: () => _load(partnerId),
                          child: const Text('Coba lagi'),
                        ),
                      ],
                    ),
                  ),
                );
              }
              var rows =
                  (result as Ok<List<Map<String, dynamic>>>?)?.value ?? [];
              if (_filter != 'semua') {
                rows = rows.where((b) => b['status'] == _filter).toList();
              }
              if (rows.isEmpty) {
                final label = _filter == 'semua'
                    ? null
                    : bookingStatusLabels[_filter] ?? _filter;
                return RefreshIndicator(
                  onRefresh: () => _load(partnerId),
                  child: ListView(
                    physics: const AlwaysScrollableScrollPhysics(),
                    children: [
                      Padding(
                        padding: const EdgeInsets.all(24),
                        child: Column(
                          children: [
                            Text(
                              label == null
                                  ? 'Belum ada pesanan di sini. Pesanan '
                                        'dari aplikasi pelanggan SEWAAN '
                                        'akan muncul di sini begitu ada '
                                        'pelanggan yang memesan layanan '
                                        'Anda.'
                                  : 'Belum ada pesanan $label.',
                              textAlign: TextAlign.center,
                            ),
                            const SizedBox(height: 12),
                            OutlinedButton(
                              onPressed: () => _load(partnerId),
                              child: const Text('Muat ulang'),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                );
              }
              return RefreshIndicator(
                onRefresh: () => _load(partnerId),
                child: ListView.builder(
                  itemCount: rows.length,
                  itemBuilder: (context, i) =>
                      _card(rows[i], partnerId, isOnline),
                ),
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _card(Map<String, dynamic> b, String partnerId, bool isOnline) {
    final status = (b['status'] as String?) ?? 'pending';
    final busy = _busyId == b['id'];
    final locked = _busyId != null;
    // Phase 17 (gate Terima): pesanan QRIS/transfer belum diklaim
    // pelanggan tidak bisa diterima mitra. Bila tidak ada baris
    // pembayaran yang tercatat, UI tidak memblokir — database tetap
    // menegakkan gate.
    final bookingId = b['id'] as String;
    final acceptBlocked =
        status == 'pending' &&
        acceptBlockedByPayment(
          paymentMethod: b['payment_method'] as String?,
          hasPaymentRow: _claims.containsKey(bookingId),
          transferClaimedAt: _claims[bookingId],
        );
    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    (b['booking_code'] as String?) ?? '-',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
                Chip(label: Text(bookingStatusLabels[status] ?? status)),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              'Jadwal: ${formatJadwalDariIso(b['scheduled_at'] as String?)}',
            ),
            Text(
              'Total: ${formatRupiah((b['total_price'] as num?)?.toInt() ?? 0)}'
              '  -  Bayar: ${labelMetodeBayar(b['payment_method'] as String?)}',
            ),
            Text('Jumlah: ${b['quantity'] ?? 1}'),
            // Phase 28: alasan pembatalan/penolakan terlihat langsung
            // di daftar (bukan hanya di detail).
            if (_cancelReasons.containsKey(b['id']))
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(
                  'Alasan: ${_cancelReasons[b['id']]}',
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ),
            // Phase 17: penjelasan gate Terima.
            if (acceptBlocked)
              const Padding(
                padding: EdgeInsets.only(top: 8),
                child: Text(
                  acceptBlockedMessage,
                  style: TextStyle(fontWeight: FontWeight.w600),
                ),
              ),
            if (LiveLocationService.isLiveStatus(status))
              PartnerLiveSharingTile(
                partnerId: partnerId,
                bookingId: b['id'] as String,
                bookingCode: b['booking_code'] as String? ?? '',
                isOnline: isOnline,
              ),
            if (busy)
              const Padding(
                padding: EdgeInsets.only(top: 8),
                child: LinearProgressIndicator(),
              )
            else
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Wrap(
                  spacing: 8,
                  children: [
                    OutlinedButton(
                      onPressed: locked
                          ? null
                          : () => context.push('/partner/pesanan/${b['id']}'),
                      child: const Text('Detail'),
                    ),
                    // Tombol Butuh Bantuan (Phase 11): satu ketukan
                    // membuka Chat Bantuan ke admin. Hanya di pesanan
                    // AKTIF; pesanan selesai/batal memakai Pengaduan.
                    if (shouldShowHelpButton(status))
                      OutlinedButton.icon(
                        onPressed: locked
                            ? null
                            : () => context
                                .push(helpChatRouteFor(isPartner: true)),
                        icon: const Icon(Icons.support_agent),
                        label: const Text('Butuh Bantuan'),
                      ),
                    if (status == 'pending') ...[
                      FilledButton(
                        onPressed: acceptBlocked || locked
                            ? null
                            : () => _transition(b, 'accepted'),
                        child: const Text('Terima'),
                      ),
                      OutlinedButton(
                        onPressed: locked ? null : () => _reject(b),
                        child: const Text('Tolak'),
                      ),
                    ],
                    if (status == 'accepted') ...[
                      FilledButton(
                        onPressed: locked ? null : () => _transition(b, 'on_the_way'),
                        child: const Text('Berangkat'),
                      ),
                      OutlinedButton(
                        onPressed: locked ? null : () => _cancel(b),
                        child: const Text('Batalkan'),
                      ),
                    ],
                    if (status == 'on_the_way') ...[
                      FilledButton(
                        onPressed: locked ? null : () => _transition(b, 'in_progress'),
                        child: const Text('Mulai kerja'),
                      ),
                      OutlinedButton(
                        onPressed: locked ? null : () => _cancel(b),
                        child: const Text('Batalkan'),
                      ),
                    ],
                    if (status == 'in_progress')
                      FilledButton(
                        onPressed: locked ? null : () => _complete(b),
                        child: const Text('Selesai'),
                      ),
                    if (status == 'completed')
                      OutlinedButton(
                        onPressed: locked ? null : () => _attachProof(b),
                        child: const Text('Lampirkan Bukti Penyelesaian'),
                      ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}
