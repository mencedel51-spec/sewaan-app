// SEWAAN MITRA — Pesanan kontrakan untuk listing saya (Phase 16).
//
// Tampilan baca saja: pemilik melihat order masuk untuk kontrakan miliknya
// (kode, harga, alur, status). Perubahan status dilakukan penyewa
// (survei cocok/tidak cocok, batal) dan admin (konfirmasi bayar, refund,
// dana diteruskan) — pemilik tidak mengubah status dari sini. Bila ada
// pertanyaan soal pesanan, pemilik menghubungi penyewa lewat chat atau
// bantuan admin.
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../core/money.dart';
import '../../core/result.dart';
import '../../data/models/kontrakan_order.dart';
import '../../data/repositories/kontrakan_repository.dart';
import '../../data/repositories/partner_repository.dart';
import '../../widgets/loading.dart';
import '../chat/chat_service.dart';
import '../partner/partner_chat_button.dart';
import 'handover_cash_section.dart';
import 'kontrakan_status.dart';
import 'survey_schedule_section.dart';

class KontrakanPartnerOrdersPage extends StatefulWidget {
  const KontrakanPartnerOrdersPage({super.key});

  @override
  State<KontrakanPartnerOrdersPage> createState() =>
      _KontrakanPartnerOrdersPageState();
}

class _KontrakanPartnerOrdersPageState
    extends State<KontrakanPartnerOrdersPage> {
  final _repo = KontrakanRepository();
  final _partnerRepo = PartnerRepository();
  late Future<Result<List<KontrakanOrder>>> _future;
  String? _openingChatId;

  @override
  void initState() {
    super.initState();
    _future = _load();
  }

  Future<Result<List<KontrakanOrder>>> _load() async {
    final profile = await _partnerRepo.myProfile();
    if (profile.isFail || profile.value == null) {
      return Fail(profile.message ?? 'Profil mitra tidak ditemukan.');
    }
    return _repo.ordersForOwner(profile.value!['id'] as String);
  }

  Future<void> _reload() async {
    final future = _load();
    if (mounted) setState(() => _future = future);
    await future;
  }

  /// Chat Penyewa (Phase 37): thread yang sama dengan "Chat Pemilik"
  /// di sisi penyewa, terikat pesanan kontrakan ini — untuk
  /// koordinasi survei. Nomor HP/WhatsApp tidak ditampilkan.
  /// Membuat thread baru butuh migrasi 0034 di cloud.
  Future<void> _openRenterChat(KontrakanOrder order) async {
    if (_openingChatId != null) return;
    setState(() => _openingChatId = order.id);
    try {
      final conversationId =
          await ChatService.openKontrakanOrderConversation(order.id);
      if (!mounted) return;
      context.push(partnerChatThreadRoute(conversationId));
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Chat penyewa belum bisa dibuka. Coba lagi ya.'),
        ),
      );
    } finally {
      if (mounted) setState(() => _openingChatId = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Pesanan Kontrakan')),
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
              return ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                children: [
                  SizedBox(
                    height: 420,
                    child: SewaanErrorView(
                      message: result.message,
                      onRetry: _reload,
                    ),
                  ),
                ],
              );
            }
            final orders = (result as Ok<List<KontrakanOrder>>?)?.value ??
                const <KontrakanOrder>[];
            if (orders.isEmpty) {
              return ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                children: const [
                  SizedBox(
                    height: 420,
                    child: SewaanEmptyState(
                      icon: Icons.home,
                      title: 'Belum ada pesanan kontrakan',
                      subtitle:
                          'Pesanan dari penyewa untuk listing '
                          'kontrakan Anda akan tampil di sini.',
                    ),
                  ),
                ],
              );
            }
            return ListView.builder(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.all(16),
              itemCount: orders.length,
              itemBuilder: (context, index) {
                final order = orders[index];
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
                          'Sewa ${formatRupiah(order.rentAmount)} • '
                          'Biaya layanan ${formatRupiah(order.serviceFee)} • '
                          'Anda terima ${formatRupiah(order.ownerAmount)}',
                        ),
                        Text(
                          '${kontrakanFlowLabel(order.flow)} • '
                          '${kontrakanDisplayStatusLabel(order.status, surveyAgreedAt: order.surveyAgreedAt)}',
                          style: TextStyle(
                            color: Theme.of(context).colorScheme.primary,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        if (order.status == 'menunggu_survei')
                          const Text(
                            'Penyewa akan datang survei (gratis, belum '
                            'bayar). Sepakati waktunya lewat chat, '
                            'tunjukkan kontrakan apa adanya.',
                          ),
                        if (order.status == 'menunggu_pembayaran' ||
                            order.status == 'menunggu_konfirmasi')
                          const Text(
                            'Penyewa cocok dan sedang membayar: QRIS '
                            'ditahan SEWAAN, atau tunai langsung ke '
                            'Anda saat serah terima kunci.',
                          ),
                        if (order.status == 'terbayar_ditahan' ||
                            order.status == 'deal')
                          const Text(
                            'Uang penyewa sudah diterima dan ditahan '
                            'SEWAAN. Sepakati serah terima kunci; '
                            'setelah itu admin meneruskan dana ke Anda '
                            'dipotong biaya layanan.',
                          ),
                        if (order.status == 'dana_diteruskan')
                          const Text(
                            'Dana sudah diteruskan admin setelah '
                            'serah terima kunci. Pesanan selesai.',
                          ),
                        if (order.status == 'survei_tidak_cocok')
                          const Text(
                            'Penyewa tidak cocok setelah survei. '
                            'Survei gratis dan belum ada pembayaran; '
                            'Anda tidak dipotong biaya apa pun.',
                          ),
                        if (order.status == 'batal')
                          const Text(
                            'Pesanan dibatalkan sebelum ada pembayaran. '
                            'Tidak ada biaya apa pun untuk Anda.',
                          ),
                        SurveyScheduleSection(
                          order: order,
                          isRenter: false,
                          onChanged: _reload,
                        ),
                        HandoverCashSection(
                          order: order,
                          isRenter: false,
                          onChanged: _reload,
                        ),
                        if (shouldShowKontrakanChatButton(order.status)) ...[
                          const SizedBox(height: 8),
                          OutlinedButton.icon(
                            onPressed: _openingChatId == order.id
                                ? null
                                : () => _openRenterChat(order),
                            icon: const Icon(Icons.chat),
                            label: Text(
                              _openingChatId == order.id
                                  ? 'Membuka chat...'
                                  : 'Chat Penyewa',
                            ),
                          ),
                        ],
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
