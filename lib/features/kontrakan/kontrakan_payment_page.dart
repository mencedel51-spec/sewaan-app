// SEWAAN — Pembayaran Kontrakan (alur 0037, keputusan Riki
// 11 Des 2026 18:34 WIB).
//
// Dua jalur bayar FINAL (Riki 18:53 WIB; tunai ke admin dihapus,
// operasi online):
// - QRIS: scan QR merchant SEWAAN, isi nominal persis, ketuk
//   "Saya Sudah Bayar" -> admin verifikasi -> uang ditahan SEWAAN
//   sampai serah terima kunci lalu diteruskan ke pemilik.
// - Tunai langsung ke pemilik saat serah terima kunci (hanya
//   setelah survei cocok): dua konfirmasi + foto, admin
//   memverifikasi online. Tanpa uang ditahan = tanpa refund.
import 'package:flutter/material.dart';

import '../../core/money.dart';
import '../../core/result.dart';
import '../../data/models/kontrakan_order.dart';
import '../../data/repositories/kontrakan_repository.dart';
import '../../widgets/loading.dart';
import '../../widgets/primary_button.dart';
import '../payment/qris_payment.dart';
import 'handover_cash_section.dart';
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
  bool _loading = false;
  String? _error;
  String? _doneMessage;

  @override
  void initState() {
    super.initState();
    _order = _repo.getOrder(widget.orderId);
  }

  Future<void> _markPaidQris() async {
    if (_loading) return;
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Sudah bayar QRIS?'),
        content: const Text(
          'Pastikan Anda sudah membayar QRIS dengan nominal persis '
          'harga sewa. Klaim ini akan diperiksa admin; uang ditahan '
          'SEWAAN sampai serah terima kunci.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Belum'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Ya, saya sudah bayar'),
          ),
        ],
      ),
    );
    if (confirm != true || !mounted) return;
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
          'Terima kasih! Pembayaran QRIS Anda akan diperiksa admin. '
          'Setelah dikonfirmasi, uang ditahan SEWAAN sampai serah '
          'terima kunci.';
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
              onRetry: () =>
                  setState(() => _order = _repo.getOrder(widget.orderId)),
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
          final canClaim = (order.status == 'menunggu_bayar' ||
                  order.status == 'menunggu_pembayaran') &&
              order.paymentMethod == null;
          final scheme = Theme.of(context).colorScheme;
          return ListView(
            padding: const EdgeInsets.all(20),
            children: [
              Text(
                'Jumlah yang dibayar: ${formatRupiah(order.rentAmount)}',
                style: const TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 8),
              Text('Kode pesanan: ${order.orderCode}'),
              Text(
                'Alur: ${kontrakanFlowLabel(order.flow)} • '
                'Status: ${kontrakanStatusLabel(order.status)}',
              ),
              const SizedBox(height: 16),
              Text(
                'Pilihan 1 — QRIS',
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(height: 4),
              const Text(
                'Scan kode QR berikut dengan aplikasi pembayaran apa '
                'pun, isi nominal PERSIS seperti jumlah di atas, lalu '
                'ketuk "Saya Sudah Bayar".',
              ),
              const SizedBox(height: 8),
              Center(
                child: Image.asset(
                  qrisQrAsset,
                  width: 260,
                  height: 260,
                  fit: BoxFit.contain,
                ),
              ),
              Center(child: Text('Merchant: $qrisMerchantName')),
              if (order.status == 'menunggu_pembayaran') ...[
                const SizedBox(height: 16),
                Text(
                  'Pilihan 2 — Tunai langsung ke pemilik saat serah '
                  'terima kunci',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 4),
                const Text(
                  'Hanya setelah survei dan hanya saat kunci '
                  'diserahkan: tukar uang dan kunci bersamaan, lalu '
                  'kedua pihak konfirmasi di aplikasi + unggah foto '
                  'serah terima/kwitansi. Admin memverifikasi dari '
                  'dashboard. Jalur ini tanpa uang ditahan SEWAAN, '
                  'jadi tanpa refund SEWAAN — perlindungannya adalah '
                  'survei dulu, tukar bersamaan, tercatat, dan '
                  'pemilik terverifikasi KTP. Pembayaran sebelum '
                  'survei atau tanpa catatan aplikasi bukan transaksi '
                  'SEWAAN dan tidak dilindungi.',
                ),
                HandoverCashSection(
                  order: order,
                  isRenter: true,
                  onChanged: () => setState(
                    () => _order = _repo.getOrder(widget.orderId),
                  ),
                ),
              ],
              if (_doneMessage != null) ...[
                const SizedBox(height: 16),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: scheme.primaryContainer,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Text(
                    _doneMessage!,
                    style: TextStyle(color: scheme.onPrimaryContainer),
                  ),
                ),
              ],
              if (_error != null) ...[
                const SizedBox(height: 12),
                Text(_error!, style: TextStyle(color: scheme.error)),
              ],
              const SizedBox(height: 16),
              if (canClaim)
                PrimaryButton(
                  label: 'Saya Sudah Bayar (QRIS)',
                  onPressed: _markPaidQris,
                  isLoading: _loading,
                  icon: Icons.check_circle,
                ),
              const SizedBox(height: 8),
              const Text(
                'Jalur QRIS: uang ditahan SEWAAN sampai serah terima '
                'kunci, baru diteruskan ke pemilik; deal batal = '
                'refund penuh. Jalur tunai ke pemilik: tanpa uang '
                'ditahan, tanpa refund SEWAAN. Jangan membayar di '
                'luar dua jalur ini.',
                style: TextStyle(fontSize: 14),
              ),
            ],
          );
        },
      ),
    );
  }
}
