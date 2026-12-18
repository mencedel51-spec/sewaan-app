// SEWAAN — Pesanan Kontrakan Saya (pelanggan, Phase 16 + alur 0037).
//
// Daftar order milik penyewa, dengan aksi sesuai status:
// - menunggu_survei (gratis) → jadwal survei + "Saya cocok" /
//   "Survei tidak cocok" / "Batalkan"
// - menunggu_pembayaran / menunggu_bayar → "Bayar" (QRIS / tunai
//   admin) + "Batalkan"
// Status lain hanya tampil (menunggu konfirmasi admin / ditahan /
// refund / selesai).
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../core/money.dart';
import '../../core/result.dart';
import '../../data/models/kontrakan_order.dart';
import '../../data/repositories/kontrakan_repository.dart';
import '../../widgets/loading.dart';
import '../chat/chat_service.dart';
import 'handover_cash_section.dart';
import 'kontrakan_status.dart';
import 'survey_schedule_section.dart';

class KontrakanMyOrdersPage extends StatefulWidget {
  const KontrakanMyOrdersPage({super.key});

  @override
  State<KontrakanMyOrdersPage> createState() => _KontrakanMyOrdersPageState();
}

class _KontrakanMyOrdersPageState extends State<KontrakanMyOrdersPage> {
  final _repo = KontrakanRepository();
  late Future<Result<List<KontrakanOrder>>> _future;
  String? _busyId;
  String? _error;
  String? _errorOrderId;
  String? _openingChatId;

  @override
  void initState() {
    super.initState();
    _future = _repo.myOrdersAsRenter();
  }

  Future<void> _reload() async {
    final future = _repo.myOrdersAsRenter();
    if (mounted) setState(() => _future = future);
    await future;
  }

  /// Dialog penegasan untuk aksi yang tidak bisa dibatalkan.
  Future<void> _confirmTransition(
    KontrakanOrder order,
    String toStatus, {
    required String title,
    required String body,
    required String confirmLabel,
  }) async {
    if (_busyId != null) return;
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: Text(body),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Batal'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(confirmLabel),
          ),
        ],
      ),
    );
    if (confirm != true || !mounted) return;
    await _transition(order, toStatus);
  }

  Future<void> _transition(KontrakanOrder order, String toStatus) async {
    setState(() {
      _busyId = order.id;
      _error = null;
      _errorOrderId = null;
    });
    final result = await _repo.transition(
      orderId: order.id,
      toStatus: toStatus,
    );
    if (!mounted) return;
    setState(() => _busyId = null);
    if (result.isFail) {
      // Error hanya di kartu pesanan terkait.
      setState(() {
        _error = result.message;
        _errorOrderId = order.id;
      });
      return;
    }
    await _reload();
  }

  /// Chat Pemilik (Phase 37): thread yang sama dengan "Chat Penyewa"
  /// di sisi pemilik, terikat pesanan kontrakan ini — untuk
  /// koordinasi survei. Nomor HP/WhatsApp tidak ditampilkan.
  Future<void> _openOwnerChat(KontrakanOrder order) async {
    if (_openingChatId != null) return;
    setState(() => _openingChatId = order.id);
    try {
      final conversationId =
          await ChatService.openKontrakanOrderConversation(order.id);
      if (!mounted) return;
      context.push('/customer/chat/mitra/$conversationId');
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Chat pemilik belum bisa dibuka. Coba lagi ya.'),
        ),
      );
    } finally {
      if (mounted) setState(() => _openingChatId = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Pesanan Kontrakan Saya')),
      body: RefreshIndicator(
        onRefresh: _reload,
        child: FutureBuilder<Result<List<KontrakanOrder>>>(
          future: _future,
          builder: (context, snapshot) {
            if (snapshot.connectionState == ConnectionState.waiting) {
              return const SewaanLoading(message: 'Memuat pesanan...');
            }
            final result = snapshot.data;
            if (result is Fail<List<KontrakanOrder>>) {
              return SewaanErrorView(
                message: result.message,
                onRetry: _reload,
              );
            }
            final orders = (result as Ok<List<KontrakanOrder>>?)?.value ??
                const <KontrakanOrder>[];
            if (orders.isEmpty) {
              return const SewaanEmptyState(
                icon: Icons.home,
                title: 'Belum ada pesanan kontrakan',
                subtitle:
                    'Pilih kontrakan di kategori Sewa Kontrakan, lalu sewa '
                    'dengan alur survei dulu atau bayar langsung.',
              );
            }
            return ListView.builder(
              padding: const EdgeInsets.all(16),
              itemCount: orders.length,
              itemBuilder: (context, index) {
                final order = orders[index];
                final actions = kontrakanRenterActions(order.status, paymentMethod: order.paymentMethod);
                return Card(
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          order.orderCode,
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                        const SizedBox(height: 4),
                        Text(
                          '${formatRupiah(order.rentAmount)} • '
                          '${kontrakanFlowLabel(order.flow)}',
                        ),
                        Text(
                          kontrakanDisplayStatusLabel(
                            order.status,
                            surveyAgreedAt: order.surveyAgreedAt,
                          ),
                          style: TextStyle(
                            color: Theme.of(context).colorScheme.primary,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        if (order.status == 'menunggu_survei')
                          const Text(
                            'Survei gratis — belum perlu bayar apa pun. '
                            'Sepakati jadwal dengan pemilik, lalu '
                            'nyatakan cocok atau tidak cocok.',
                          ),
                        if (order.status == 'menunggu_pembayaran')
                          const Text(
                            'Anda cocok dengan kontrakan ini. Lanjutkan '
                            'pembayaran: QRIS ditahan SEWAAN sampai '
                            'serah terima kunci, atau tunai langsung '
                            'ke pemilik saat serah terima kunci.',
                          ),
                        if (order.status == 'terbayar_ditahan')
                          const Text(
                            'Pembayaran diterima dan ditahan SEWAAN. '
                            'Sepakati serah terima kunci dengan '
                            'pemilik lewat chat.',
                          ),
                        if (order.status == 'survei_tidak_cocok')
                          const Text(
                            'Survei gratis dan belum ada pembayaran, '
                            'jadi tidak ada uang yang perlu '
                            'dikembalikan. Pesanan selesai di sini.',
                          ),
                        if (order.status == 'refund')
                          const Text(
                            'Refund penuh sudah dikembalikan.',
                          ),
                        if (order.status == 'dana_diteruskan')
                          const Text(
                            'Dana sudah diteruskan ke pemilik. Selamat '
                            'menempati kontrakan baru!',
                          ),
                        SurveyScheduleSection(
                          order: order,
                          isRenter: true,
                          onChanged: _reload,
                        ),
                        HandoverCashSection(
                          order: order,
                          isRenter: true,
                          onChanged: _reload,
                        ),
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 8,
                          children: [
                            if (actions.contains('bayar'))
                              FilledButton(
                                onPressed: _busyId != null
                                    ? null
                                    : () => context.push(
                                          '/customer/kontrakan/bayar/${order.id}',
                                        ),
                                child: const Text('Bayar'),
                              ),
                            if (actions.contains('batal'))
                              OutlinedButton(
                                onPressed: _busyId != null
                                    ? null
                                    : () => _confirmTransition(
                                          order,
                                          'batal',
                                          title: 'Batalkan pesanan kontrakan?',
                                          body:
                                              'Pesanan ini akan dibatalkan '
                                              'dan tidak bisa dilanjutkan. '
                                              'Survei gratis, jadi tidak '
                                              'ada uang yang bergerak.',
                                          confirmLabel: 'Ya, batalkan',
                                        ),
                                child: const Text('Batalkan'),
                              ),
                            if (actions.contains('cocok'))
                              FilledButton(
                                onPressed: _busyId != null
                                    ? null
                                    : () => _confirmTransition(
                                          order,
                                          'menunggu_pembayaran',
                                          title: 'Anda cocok dengan '
                                              'kontrakan ini?',
                                          body:
                                              'Setelah ini Anda lanjut ke '
                                              'pembayaran: QRIS ditahan '
                                              'SEWAAN sampai serah terima '
                                              'kunci, atau tunai ke '
                                              'pemilik saat serah terima '
                                              'kunci.',
                                          confirmLabel: 'Ya, saya cocok',
                                        ),
                                child: const Text('Saya cocok, lanjut bayar'),
                              ),
                            if (actions.contains('survei_tidak_cocok'))
                              OutlinedButton(
                                onPressed: _busyId != null
                                    ? null
                                    : () => _confirmTransition(
                                          order,
                                          'survei_tidak_cocok',
                                          title: 'Survei tidak cocok?',
                                          body:
                                              'Pesanan akan ditutup. '
                                              'Survei gratis dan belum '
                                              'ada pembayaran, jadi tidak '
                                              'ada uang yang perlu '
                                              'dikembalikan.',
                                          confirmLabel: 'Ya, tidak cocok',
                                        ),
                                child: const Text('Survei tidak cocok'),
                              ),
                            if (shouldShowKontrakanChatButton(order.status))
                              OutlinedButton.icon(
                                onPressed: _openingChatId == order.id
                                    ? null
                                    : () => _openOwnerChat(order),
                                icon: const Icon(Icons.chat),
                                label: Text(
                                  _openingChatId == order.id
                                      ? 'Membuka chat...'
                                      : 'Chat Pemilik',
                                ),
                              ),
                          ],
                        ),
                        if (_error != null &&
                            _errorOrderId == order.id &&
                            _busyId == null)
                          Padding(
                            padding: const EdgeInsets.only(top: 8),
                            child: Text(
                              _error!,
                              style: TextStyle(
                                color: Theme.of(context).colorScheme.error,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                );
              },
            );
          },
        ),
      ),
    );
  }
}
