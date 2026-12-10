// SEWAAN — Pembayaran Kontrakan (transfer manual, Phase 16).
//
// Kontrakan TANPA tunai: penyewa transfer ke rekening SEWAAN
// (platform_settings, sama seperti transfer manual pesanan jasa), lalu
// ketuk "Saya Sudah Transfer". Status tetap menunggu_konfirmasi sampai
// ADMIN mengonfirmasi (kontrakan_transition). Dana ditahan SEWAAN sebagai
// escrow sampai survei/deal selesai.
import 'package:flutter/material.dart';

import '../../app/theme.dart';
import '../../core/money.dart';
import '../../core/result.dart';
import '../../data/models/kontrakan_order.dart';
import '../../data/repositories/kontrakan_repository.dart';
import '../../data/repositories/payment_repository.dart';
import '../../widgets/loading.dart';
import '../../widgets/primary_button.dart';
import 'kontrakan_status.dart';

class KontrakanPaymentPage extends StatefulWidget {
  const KontrakanPaymentPage({required this.orderId, super.key});

  final String orderId;

  @override
  State<KontrakanPaymentPage> createState() => _KontrakanPaymentPageState();
}

class _KontrakanPaymentPageState extends State<KontrakanPaymentPage> {
  final _repo = KontrakanRepository();
  late Future<Result<KontrakanOrder>> _order;
  late Future<List<ManualBankAccount>> _accounts;
  bool _loading = false;
  String? _error;
  String? _doneMessage;

  @override
  void initState() {
    super.initState();
    _order = _repo.getOrder(widget.orderId);
    _accounts = PaymentRepository().manualBankAccounts().then((r) {
      if (r.isFail) throw Exception(r.message);
      return r.value!;
    });
  }

  Future<void> _markTransferred() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    final marked = await _repo.transition(
      orderId: widget.orderId,
      toStatus: 'menunggu_konfirmasi',
    );
    if (!mounted) return;
    setState(() => _loading = false);
    if (marked.isFail) {
      setState(() => _error = marked.message);
      return;
    }
    setState(() {
      _doneMessage =
          'Terima kasih! Transfer Anda akan diperiksa admin. Setelah '
          'dikonfirmasi, dana ditahan SEWAAN sampai survei/deal selesai.';
      _order = _repo.getOrder(widget.orderId);
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Bayar Sewa Kontrakan')),
      body: FutureBuilder<Result<KontrakanOrder>>(
        future: _order,
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const SewaanLoading(message: 'Memuat pesanan...');
          }
          final result = snapshot.data;
          if (result is Fail<KontrakanOrder>) {
            return SewaanErrorView(
              message: result.message,
              onRetry: () => setState(() => _order = _repo.getOrder(widget.orderId)),
            );
          }
          final order = (result as Ok<KontrakanOrder>?)?.value;
          if (order == null) {
            return const SewaanEmptyState(
              icon: Icons.home,
              title: 'Pesanan tidak ditemukan',
              subtitle: 'Mungkin pesanan sudah dibatalkan.',
            );
          }
          final claimed = order.status != 'menunggu_bayar';
          return Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Jumlah yang harus ditransfer: ${formatRupiah(order.rentAmount)}',
                  style: const TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  'Kode pesanan (tulis di berita transfer): ${order.orderCode}',
                ),
                Text(
                  'Alur: ${kontrakanFlowLabel(order.flow)} • '
                  'Status: ${kontrakanStatusLabel(order.status)}',
                ),
                const SizedBox(height: 16),
                const Text(
                  'Transfer ke salah satu rekening berikut, dengan jumlah '
                  'PERSIS seperti di atas:',
                  style: TextStyle(fontSize: 16),
                ),
                const SizedBox(height: 12),
                Expanded(
                  child: FutureBuilder<List<ManualBankAccount>>(
                    future: _accounts,
                    builder: (context, snap) {
                      if (snap.connectionState == ConnectionState.waiting) {
                        return const SewaanLoading(
                          message: 'Memuat rekening tujuan...',
                        );
                      }
                      if (snap.hasError || (snap.data ?? []).isEmpty) {
                        return const SewaanEmptyState(
                          icon: Icons.account_balance,
                          title: 'Rekening belum diatur',
                          subtitle: 'Admin SEWAAN belum mengisi rekening '
                              'tujuan. Silakan hubungi bantuan.',
                        );
                      }
                      return ListView.builder(
                        itemCount: snap.data!.length,
                        itemBuilder: (context, index) {
                          final account = snap.data![index];
                          return Card(
                            child: ListTile(
                              leading: const Icon(
                                Icons.account_balance,
                                size: 32,
                              ),
                              title: Text(account.bank),
                              subtitle: Text(
                                '${account.accountNumber}\n'
                                'a.n. ${account.holder}',
                              ),
                              isThreeLine: true,
                            ),
                          );
                        },
                      );
                    },
                  ),
                ),
                if (_doneMessage != null)
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: const Color(0xFFE6F7F1),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Text(
                      _doneMessage!,
                      style: const TextStyle(color: SewaanColors.onLight),
                    ),
                  ),
                if (_error != null) ...[
                  const SizedBox(height: 12),
                  Text(_error!, style: const TextStyle(color: Colors.red)),
                ],
                const SizedBox(height: 12),
                if (!claimed)
                  PrimaryButton(
                    label: 'Saya Sudah Transfer',
                    onPressed: _markTransferred,
                    isLoading: _loading,
                    icon: Icons.check_circle,
                  ),
                const SizedBox(height: 8),
                const Text(
                  'Dana Anda ditahan SEWAAN sampai survei/deal selesai. '
                  'Bila survei tidak cocok, uang kembali penuh tanpa '
                  'potongan. Simpan bukti transfer Anda.',
                  style: TextStyle(fontSize: 14),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}
