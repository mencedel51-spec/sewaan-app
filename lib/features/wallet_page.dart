// SEWAAN — Dompet saldo Fase 5 (Riki 14 Des 2026).
// Isi saldo: QRIS statis + klaim, admin konfirmasi manual.
// Bayar dari saldo ditahan garansi 7 hari.
import 'package:flutter/material.dart';

import '../core/money.dart';
import '../core/supabase_client.dart';

class WalletPage extends StatefulWidget {
  const WalletPage({super.key});

  @override
  State<WalletPage> createState() => _WalletPageState();
}

class _WalletPageState extends State<WalletPage> {
  late Future<Map<String, dynamic>> _future;

  @override
  void initState() {
    super.initState();
    _future = _load();
  }

  Future<Map<String, dynamic>> _load() async {
    final uid = SewaanSupabase.userId;
    if (uid == null) return {};
    final bal = await SewaanSupabase.client
        .from('wallet_balances')
        .select('balance, held')
        .eq('user_id', uid)
        .maybeSingle();
    final tx = await SewaanSupabase.client
        .from('wallet_transactions')
        .select('kind, amount, status, note, created_at')
        .eq('user_id', uid)
        .order('created_at', ascending: false)
        .limit(30);
    return {'bal': bal, 'tx': tx};
  }

  Future<void> _topupClaim() async {
    final controller = TextEditingController();
    final amount = await showDialog<int>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Isi Saldo'),
        content: SingleChildScrollView(
          child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text(
              '1) Tulis nominal.\n'
              '2) Pindai QRIS di bawah dan bayar.\n'
              '3) Ketuk Saya Sudah Bayar.\n'
              'Saldo masuk setelah admin mengonfirmasi.',
            ),
            const SizedBox(height: 12),
            Image.asset(
              'assets/qris/qris-sewaan-home-service.jpg',
              width: 220,
              height: 220,
              fit: BoxFit.contain,
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              children: [
                for (final v in [10000, 20000, 50000, 100000])
                  ChoiceChip(
                    label: Text('Rp$v'),
                    selected: false,
                    onSelected: (_) => controller.text = '$v',
                  ),
              ],
            ),
            const SizedBox(height: 12),
            TextField(
              controller: controller,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(
                labelText: 'Nominal (Rp)',
                prefixText: 'Rp ',
              ),
            ),
          ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Batal'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(
              int.tryParse(controller.text.replaceAll(RegExp(r'[^0-9]'), '')),
            ),
            child: const Text('Saya Sudah Bayar'),
          ),
        ],
      ),
    );
    if (amount == null || amount <= 0 || !mounted) return;
    try {
      await SewaanSupabase.client.from('wallet_transactions').insert({
        'user_id': SewaanSupabase.userId,
        'kind': 'topup_claim',
        'amount': amount,
        'status': 'pending',
        'note': 'Klaim isi saldo QRIS, menunggu konfirmasi admin.',
      });
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Klaim terkirim. Saldo masuk setelah admin konfirmasi.',
          ),
        ),
      );
      setState(() => _future = _load());
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Klaim gagal terkirim. Coba lagi sebentar lagi.'),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Dompet Saldo')),
      body: FutureBuilder<Map<String, dynamic>>(
        future: _future,
        builder: (context, snap) {
          if (snap.connectionState == ConnectionState.waiting) {
            return const Center(child: CircularProgressIndicator());
          }
          final bal = snap.data?['bal'] as Map?;
          final balance = (bal?['balance'] as num?)?.toInt() ?? 0;
          final held = (bal?['held'] as num?)?.toInt() ?? 0;
          final tx = (snap.data?['tx'] as List?) ?? [];
          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Card(
                color: const Color(0xFF006B4F),
                child: Padding(
                  padding: const EdgeInsets.all(20),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Saldo Anda',
                        style: TextStyle(color: Colors.white),
                      ),
                      Text(
                        formatRupiah(balance),
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 32,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      if (held > 0)
                        Text(
                          'Ditahan garansi 7 hari: ${formatRupiah(held)}',
                          style: const TextStyle(color: Colors.white),
                        ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 12),
              FilledButton.icon(
                icon: const Icon(Icons.add),
                label: const Text('Isi Saldo'),
                onPressed: _topupClaim,
              ),
              const SizedBox(height: 16),
              Text(
                'Riwayat',
                style: Theme.of(context).textTheme.titleMedium,
              ),
              if (tx.isEmpty)
                const Text('Belum ada transaksi saldo.'),
              for (final row in tx)
                ListTile(
                  title: Text(_kindLabel(row['kind'] as String? ?? '')),
                  subtitle: Text(
                    '${row['status'] ?? ''} • ${row['note'] ?? ''}',
                  ),
                  trailing: Text(
                    formatRupiah((row['amount'] as num?)?.toInt() ?? 0),
                  ),
                ),
              const SizedBox(height: 12),
              const Text(
                'Bayar dari saldo: uang ditahan SEWAAN selama '
                'garansi 7 hari, diteruskan ke mitra setelah '
                'Anda konfirmasi hasil kerja atau lewat 7 hari '
                'tanpa keluhan. DP pekerjaan besar di atas '
                'Rp500.000 sebesar 30% juga lewat saldo.',
              ),
            ],
          );
        },
      ),
    );
  }

  String _kindLabel(String kind) => switch (kind) {
    'topup_claim' => 'Klaim isi saldo',
    'topup_confirmed' => 'Isi saldo masuk',
    'pay_held' => 'Bayar (ditahan garansi)',
    'release_to_partner' => 'Diteruskan ke mitra',
    'refund' => 'Pengembalian saldo',
    'dp_held' => 'DP pekerjaan besar (ditahan)',
    'service_fee_deposit' => 'Setor biaya layanan',
    _ => kind,
  };
}
