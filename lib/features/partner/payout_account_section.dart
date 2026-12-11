// SEWAAN MITRA — Rekening Pencairan di profil mitra (0041).
//
// Tujuan transfer hasil pesanan QRIS + kontrakan QRIS. Nama
// pemilik diarahkan sama dengan KTP. Hanya admin + mitra pemilik
// yang bisa melihat (RLS); perubahan tercatat di server.
import 'package:flutter/material.dart';

import '../../core/result.dart';
import '../../data/repositories/payout_repository.dart';

class PayoutAccountSection extends StatefulWidget {
  const PayoutAccountSection({required this.partnerProfileId, super.key});

  final String partnerProfileId;

  @override
  State<PayoutAccountSection> createState() => _PayoutAccountSectionState();
}

class _PayoutAccountSectionState extends State<PayoutAccountSection> {
  final _repo = PayoutRepository();
  String _method = 'ewallet';
  String _provider = 'DANA';
  final _number = TextEditingController();
  final _name = TextEditingController();
  final _bankName = TextEditingController();
  bool _loaded = false;
  bool _busy = false;
  String? _error;

  static const _ewallets = ['DANA', 'OVO', 'GoPay', 'ShopeePay'];

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _number.dispose();
    _name.dispose();
    _bankName.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final result = await _repo.myAccount(widget.partnerProfileId);
    if (!mounted) return;
    setState(() {
      _loaded = true;
      if (result is Ok<PayoutAccount?> && result.value != null) {
        final account = result.value!;
        _method = account.method;
        if (account.method == 'ewallet') {
          _provider = _ewallets.contains(account.providerName)
              ? account.providerName
              : 'DANA';
        } else {
          _bankName.text = account.providerName;
        }
        _number.text = account.accountNumber;
        _name.text = account.accountName;
      } else if (result is Fail<PayoutAccount?>) {
        _error = result.message;
      }
    });
  }

  Future<void> _save() async {
    final provider = _method == 'ewallet' ? _provider : _bankName.text;
    final problem = validatePayoutAccount(
      providerName: provider,
      accountNumber: _number.text,
      accountName: _name.text,
    );
    if (problem != null) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(problem)));
      return;
    }
    setState(() => _busy = true);
    final result = await _repo.saveAccount(
      PayoutAccount(
        partnerProfileId: widget.partnerProfileId,
        method: _method,
        providerName: provider,
        accountNumber: _number.text,
        accountName: _name.text,
      ),
    );
    if (!mounted) return;
    setState(() => _busy = false);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          result is Fail<void>
              ? result.message
              : 'Rekening pencairan disimpan.',
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Rekening Pencairan',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 4),
            const Text(
              'Tujuan transfer hasil pesanan QRIS dan kontrakan '
              'QRIS. Admin mentransfer setelah pekerjaan selesai '
              'dan terkonfirmasi. Nama pemilik sebaiknya sama '
              'dengan KTP. Data ini hanya terlihat oleh Anda dan '
              'admin.',
            ),
            if (_error != null) ...[
              const SizedBox(height: 8),
              Text(_error!, style: TextStyle(color: scheme.error)),
            ],
            const SizedBox(height: 12),
            SegmentedButton<String>(
              segments: const [
                ButtonSegment(value: 'ewallet', label: Text('E-wallet')),
                ButtonSegment(value: 'bank', label: Text('Bank')),
              ],
              selected: {_method},
              onSelectionChanged: _loaded && !_busy
                  ? (selected) => setState(() => _method = selected.first)
                  : null,
            ),
            const SizedBox(height: 12),
            if (_method == 'ewallet')
              Wrap(
                spacing: 8,
                children: [
                  for (final wallet in _ewallets)
                    ChoiceChip(
                      label: Text(wallet),
                      selected: _provider == wallet,
                      onSelected: _loaded && !_busy
                          ? (_) => setState(() => _provider = wallet)
                          : null,
                    ),
                ],
              )
            else
              TextField(
                controller: _bankName,
                enabled: _loaded && !_busy,
                decoration: const InputDecoration(
                  labelText: 'Nama bank',
                  hintText: 'contoh: BCA / BRI / SeaBank',
                  border: OutlineInputBorder(),
                ),
              ),
            const SizedBox(height: 12),
            TextField(
              controller: _number,
              enabled: _loaded && !_busy,
              keyboardType: TextInputType.number,
              decoration: InputDecoration(
                labelText: _method == 'ewallet'
                    ? 'Nomor HP e-wallet'
                    : 'Nomor rekening',
                border: const OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _name,
              enabled: _loaded && !_busy,
              decoration: const InputDecoration(
                labelText: 'Nama pemilik (sesuai KTP)',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 12),
            FilledButton(
              onPressed: _loaded && !_busy ? _save : null,
              child: const Text('Simpan rekening pencairan'),
            ),
          ],
        ),
      ),
    );
  }
}
