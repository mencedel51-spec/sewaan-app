// SEWAAN MITRA — Setor biaya layanan tunai (0077, perintah Riki
// 19 Des 2026 04:34 WIB). Pesanan tunai: pelanggan membayar harga +
// biaya layanan Rp1.000 ke mitra; upah mitra utuh, biaya layanannya
// disetor ke SEWAAN lewat QRIS statis (klaim, admin konfirmasi) atau
// potong saldo dompet. Kartu ini hanya tampil bila ada tagihan belum
// setor / menunggu konfirmasi; tidak ada tagihan = tidak tampil.
import 'package:flutter/material.dart';

import '../../core/errors.dart';
import '../../core/money.dart';
import '../../core/result.dart';
import '../../core/supabase_client.dart';
import '../../data/repositories/payment_repository.dart';
import '../payment/qris_payment.dart';

class ServiceFeeDeposit {
  const ServiceFeeDeposit({
    required this.id,
    required this.bookingCode,
    required this.amount,
    required this.status,
    this.adminNote,
  });

  final String id;
  final String bookingCode;
  final int amount;

  /// unpaid = belum setor, claimed = menunggu konfirmasi admin.
  final String status;
  final String? adminNote;

  bool get isClaimed => status == 'claimed';
}

/// Label status tagihan setor (murni, teruji).
String serviceFeeDepositStatusLabel(String status) => switch (status) {
  'unpaid' => 'Belum disetor',
  'claimed' => 'Menunggu konfirmasi admin',
  'paid' => 'Lunas',
  'cancelled' => 'Dibatalkan',
  _ => 'Status tidak dikenal',
};

/// Total yang masih harus disetor (belum setor saja; yang menunggu
/// konfirmasi tidak dihitung lagi supaya tidak setor dobel).
int serviceFeeDepositOutstanding(List<ServiceFeeDeposit> deposits) => deposits
    .where((d) => d.status == 'unpaid')
    .fold(0, (sum, d) => sum + d.amount);

class ServiceFeeDepositRepository {
  get _client => SewaanSupabase.client;

  Future<Result<List<ServiceFeeDeposit>>> myOutstanding() async {
    try {
      final rows = await _client
          .from('service_fee_deposits')
          .select(
            'id, amount, status, admin_note, created_at, '
            'bookings(booking_code)',
          )
          .inFilter('status', ['unpaid', 'claimed'])
          .order('created_at');
      return Result.ok([
        for (final row in rows as List)
          ServiceFeeDeposit(
            id: row['id'] as String,
            bookingCode:
                ((row['bookings'] as Map?)?['booking_code'] as String?) ?? '-',
            amount: (row['amount'] as num?)?.toInt() ?? 0,
            status: row['status'] as String,
            adminNote: row['admin_note'] as String?,
          ),
      ]);
    } catch (e) {
      return Result.fail(SewaanErrorMessages.from(e));
    }
  }

  Future<Result<int>> walletBalance() async {
    try {
      final uid = SewaanSupabase.userId;
      if (uid == null) return Result.ok(0);
      final row = await _client
          .from('wallet_balances')
          .select('balance')
          .eq('user_id', uid)
          .maybeSingle();
      return Result.ok((row?['balance'] as num?)?.toInt() ?? 0);
    } catch (e) {
      return Result.fail(SewaanErrorMessages.from(e));
    }
  }

  Future<Result<void>> claimQris(String depositId) async {
    try {
      await _client.rpc(
        'claim_service_fee_deposit_qris',
        params: {'p_deposit_id': depositId},
      );
      return Result.ok(null);
    } catch (e) {
      return Result.fail(SewaanErrorMessages.from(e));
    }
  }

  Future<Result<void>> payWithWallet(String depositId) async {
    try {
      await _client.rpc(
        'pay_service_fee_deposit_wallet',
        params: {'p_deposit_id': depositId},
      );
      return Result.ok(null);
    } catch (e) {
      return Result.fail(SewaanErrorMessages.from(e));
    }
  }
}

class ServiceFeeDepositSection extends StatefulWidget {
  const ServiceFeeDepositSection({super.key});

  @override
  State<ServiceFeeDepositSection> createState() =>
      _ServiceFeeDepositSectionState();
}

class _ServiceFeeDepositSectionState extends State<ServiceFeeDepositSection> {
  final _repo = ServiceFeeDepositRepository();
  List<ServiceFeeDeposit>? _deposits;
  int _balance = 0;
  String? _error;
  bool _loading = true;
  String? _busyId;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    final deposits = await _repo.myOutstanding();
    final balance = await _repo.walletBalance();
    if (!mounted) return;
    setState(() {
      _loading = false;
      _deposits = deposits.value;
      _balance = balance.value ?? 0;
      _error = deposits is Fail<List<ServiceFeeDeposit>>
          ? deposits.message
          : null;
    });
  }

  void _snack(String message) {
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _claimQris(ServiceFeeDeposit deposit) async {
    final qrUrl = await PaymentRepository().qrisQrUrl();
    if (!mounted) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Setor via QRIS'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                '1) Pindai QRIS di bawah.\n'
                '2) Bayar tepat ${formatRupiah(deposit.amount)} '
                'untuk pesanan ${deposit.bookingCode}.\n'
                '3) Ketuk Saya Sudah Setor.\n'
                'Setoran lunas setelah admin mengonfirmasi.',
              ),
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: qrUrl != null
                    ? Image.network(
                        qrUrl,
                        width: 220,
                        height: 220,
                        fit: BoxFit.contain,
                        errorBuilder: (context, error, stackTrace) =>
                            _bundledQr(),
                      )
                    : _bundledQr(),
              ),
              const SizedBox(height: 8),
              Text(
                qrisMerchantName,
                style: Theme.of(context).textTheme.titleMedium
                    ?.copyWith(fontWeight: FontWeight.bold),
              ),
              Text(
                formatRupiah(deposit.amount),
                style: Theme.of(context).textTheme.headlineSmall,
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Belum'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Saya Sudah Setor'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() => _busyId = deposit.id);
    final result = await _repo.claimQris(deposit.id);
    if (!mounted) return;
    setState(() => _busyId = null);
    _snack(
      result is Fail<void>
          ? result.message
          : 'Klaim setor terkirim. Menunggu konfirmasi admin — '
                'jangan setor lagi.',
    );
    if (result is Ok<void>) _load();
  }

  Widget _bundledQr() {
    return Image.asset(
      qrisQrAsset,
      width: 220,
      height: 220,
      fit: BoxFit.contain,
      errorBuilder: (context, error, stackTrace) => const SizedBox(
        width: 220,
        height: 220,
        child: Center(
          child: Text(
            'Gambar QR belum bisa dimuat. '
            'Coba lagi sebentar lagi.',
            textAlign: TextAlign.center,
          ),
        ),
      ),
    );
  }

  Future<void> _payWithWallet(ServiceFeeDeposit deposit) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Potong saldo dompet?'),
        content: Text(
          'Saldo Anda ${formatRupiah(_balance)} akan dipotong '
          '${formatRupiah(deposit.amount)} untuk setor biaya layanan '
          'pesanan ${deposit.bookingCode}. Setelah itu tagihan '
          'langsung lunas.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Batal'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Ya, Potong Saldo'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() => _busyId = deposit.id);
    final result = await _repo.payWithWallet(deposit.id);
    if (!mounted) return;
    setState(() => _busyId = null);
    _snack(
      result is Fail<void>
          ? result.message
          : 'Setoran lunas lewat potong saldo. Terima kasih.',
    );
    if (result is Ok<void>) _load();
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) return const SizedBox.shrink();
    if (_error != null) {
      return Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            children: [
              Expanded(child: Text('Tagihan setor belum bisa dimuat. $_error')),
              TextButton(onPressed: _load, child: const Text('Coba lagi')),
            ],
          ),
        ),
      );
    }
    return ServiceFeeDepositCard(
      deposits: _deposits ?? const <ServiceFeeDeposit>[],
      balance: _balance,
      busyId: _busyId,
      onClaimQris: _claimQris,
      onPayWallet: _payWithWallet,
    );
  }
}

/// Kartu tagihan setor (presentasi murni, teruji widget). Tidak ada
/// tagihan = tidak tampil sama sekali.
class ServiceFeeDepositCard extends StatelessWidget {
  const ServiceFeeDepositCard({
    required this.deposits,
    required this.balance,
    required this.onClaimQris,
    required this.onPayWallet,
    this.busyId,
    super.key,
  });

  final List<ServiceFeeDeposit> deposits;
  final int balance;
  final String? busyId;
  final void Function(ServiceFeeDeposit deposit) onClaimQris;
  final void Function(ServiceFeeDeposit deposit) onPayWallet;

  @override
  Widget build(BuildContext context) {
    if (deposits.isEmpty) return const SizedBox.shrink();
    final scheme = Theme.of(context).colorScheme;
    final outstanding = serviceFeeDepositOutstanding(deposits);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  Icons.account_balance_wallet_outlined,
                  color: scheme.primary,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Setor Biaya Layanan',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            const Text(
              'Pelanggan membayar tunai termasuk biaya layanan '
              'SEWAAN. Upah Anda tetap utuh — setor biaya '
              'layanannya saja ke SEWAAN.',
            ),
            if (outstanding > 0)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(
                  'Total belum disetor: ${formatRupiah(outstanding)}',
                  style: const TextStyle(fontWeight: FontWeight.bold),
                ),
              ),
            const SizedBox(height: 8),
            for (final deposit in deposits) ...[
              const Divider(),
              Text(
                'Pesanan ${deposit.bookingCode} \u2022 '
                '${formatRupiah(deposit.amount)}',
                style: const TextStyle(fontWeight: FontWeight.bold),
              ),
              Text(serviceFeeDepositStatusLabel(deposit.status)),
              if (deposit.isClaimed)
                const Text(
                  'Admin sedang memeriksa setoran QRIS Anda. '
                  'Jangan setor lagi.',
                ),
              if (!deposit.isClaimed &&
                  (deposit.adminNote?.trim().isNotEmpty ?? false))
                Text('Catatan admin: ${deposit.adminNote}'),
              if (!deposit.isClaimed) ...[
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    FilledButton.icon(
                      onPressed: busyId == deposit.id
                          ? null
                          : () => onClaimQris(deposit),
                      icon: const Icon(Icons.qr_code_2),
                      label: const Text('Setor via QRIS'),
                    ),
                    OutlinedButton.icon(
                      onPressed:
                          busyId == deposit.id || balance < deposit.amount
                          ? null
                          : () => onPayWallet(deposit),
                      icon: const Icon(Icons.wallet_outlined),
                      label: const Text('Potong Saldo'),
                    ),
                  ],
                ),
                if (balance < deposit.amount)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(
                      'Saldo dompet Anda ${formatRupiah(balance)}, '
                      'belum cukup untuk potong saldo. '
                      'Setor via QRIS saja.',
                    ),
                  )
                else
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text('Saldo dompet Anda: ${formatRupiah(balance)}'),
                  ),
              ],
            ],
          ],
        ),
      ),
    );
  }
}
