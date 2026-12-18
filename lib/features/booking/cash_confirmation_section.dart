// SEWAAN — Konfirmasi tunai dua pihak (0042, perintah Riki
// 11 Des 2026 22:52 WIB). Dipakai detail pesanan mitra +
// pelanggan untuk pesanan tunai selesai (termasuk yang lama).
import 'package:flutter/material.dart';

import '../../core/date_format.dart';
import '../../core/result.dart';
import '../../core/supabase_client.dart';

class CashPaymentState {
  const CashPaymentState({
    required this.status,
    this.partnerConfirmedAt,
    this.customerConfirmedAt,
    this.paidAt,
  });

  final String status;
  final DateTime? partnerConfirmedAt;
  final DateTime? customerConfirmedAt;
  final DateTime? paidAt;

  bool get isPaid => status == 'paid';
}

class CashConfirmationRepository {
  final _client = SewaanSupabase.client;

  Future<Result<CashPaymentState?>> stateFor(String bookingId) async {
    try {
      final row = await _client
          .from('payments')
          .select(
            'status, paid_at, cash_partner_confirmed_at, '
            'cash_customer_confirmed_at',
          )
          .eq('booking_id', bookingId)
          .order('created_at')
          .limit(1)
          .maybeSingle();
      if (row == null) return Result.ok(null);
      DateTime? parse(Object? v) =>
          v == null ? null : DateTime.tryParse(v as String);
      return Result.ok(
        CashPaymentState(
          status: row['status'] as String,
          paidAt: parse(row['paid_at']),
          partnerConfirmedAt: parse(row['cash_partner_confirmed_at']),
          customerConfirmedAt: parse(row['cash_customer_confirmed_at']),
        ),
      );
    } catch (_) {
      return Result.fail(
        'Status pembayaran belum bisa dimuat. Periksa internet Anda, lalu coba lagi.',
      );
    }
  }

  Future<Result<void>> confirm(String bookingId) async {
    try {
      await _client.rpc(
        'confirm_cash_payment',
        params: {'p_booking_id': bookingId},
      );
      return Result.ok(null);
    } catch (_) {
      return Result.fail(
        'Konfirmasi gagal. Periksa internet Anda, lalu coba lagi.',
      );
    }
  }
}

/// Teks status konfirmasi (murni, teruji).
String cashConfirmationLabel({
  required bool isPartner,
  required CashPaymentState state,
}) {
  if (state.isPaid) {
    return state.paidAt == null
        ? 'Lunas'
        : 'Lunas • ${formatJadwalIndonesia(state.paidAt!)}';
  }
  final mine = isPartner
      ? state.partnerConfirmedAt
      : state.customerConfirmedAt;
  final theirs = isPartner
      ? state.customerConfirmedAt
      : state.partnerConfirmedAt;
  if (mine != null && theirs == null) {
    return isPartner
        ? 'Menunggu konfirmasi pelanggan'
        : 'Menunggu konfirmasi mitra';
  }
  if (mine == null && theirs != null) {
    return isPartner
        ? 'Pelanggan menyatakan sudah membayar — konfirmasi '
              'bila uang sudah Anda terima'
        : 'Mitra menyatakan uang sudah diterima — konfirmasi '
              'bila Anda sudah membayar';
  }
  return 'Belum ada konfirmasi tunai';
}

class CashConfirmationSection extends StatefulWidget {
  const CashConfirmationSection({
    required this.bookingId,
    required this.isPartner,
    super.key,
  });

  final String bookingId;
  final bool isPartner;

  @override
  State<CashConfirmationSection> createState() =>
      _CashConfirmationSectionState();
}

class _CashConfirmationSectionState extends State<CashConfirmationSection> {
  final _repo = CashConfirmationRepository();
  CashPaymentState? _state;
  bool _loading = true;
  String? _loadError;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _loadError = null;
    });
    final result = await _repo.stateFor(widget.bookingId);
    if (!mounted) return;
    setState(() {
      _loading = false;
      _state = result.value;
      _loadError = result is Fail<CashPaymentState?> ? result.message : null;
    });
  }

  Future<void> _confirm() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Konfirmasi pembayaran tunai'),
        content: Text(
          widget.isPartner
              ? 'Anda menyatakan uang tunai sudah Anda terima. '
                    'Konfirmasi ini tidak bisa dibatalkan.'
              : 'Anda menyatakan sudah membayar tunai ke mitra. '
                    'Konfirmasi ini tidak bisa dibatalkan.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Batal'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Ya, Konfirmasi'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() => _busy = true);
    final result = await _repo.confirm(widget.bookingId);
    if (!mounted) return;
    setState(() => _busy = false);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          result is Fail<void>
              ? result.message
              : 'Konfirmasi tunai tercatat.',
        ),
      ),
    );
    if (result is Ok<void>) _load();
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Card(
        child: Padding(
          padding: EdgeInsets.all(12),
          child: Row(
            children: [
              SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
              SizedBox(width: 10),
              Expanded(child: Text('Memuat status pembayaran tunai\u2026')),
            ],
          ),
        ),
      );
    }
    if (_loadError != null) {
      return Card(
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            children: [
              Expanded(child: Text(_loadError!)),
              TextButton(onPressed: _load, child: const Text('Coba Lagi')),
            ],
          ),
        ),
      );
    }
    final state = _state;
    if (state == null) {
      return const Card(
        child: Padding(
          padding: EdgeInsets.all(12),
          child: Text(
            'Belum ada catatan pembayaran tunai untuk pesanan ini.',
          ),
        ),
      );
    }
    final mine = widget.isPartner
        ? state.partnerConfirmedAt
        : state.customerConfirmedAt;
    final scheme = Theme.of(context).colorScheme;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  state.isPaid
                      ? Icons.check_circle
                      : Icons.payments_outlined,
                  color: scheme.primary,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Pembayaran tunai',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              cashConfirmationLabel(
                isPartner: widget.isPartner,
                state: state,
              ),
            ),
            if (!state.isPaid && mine == null) ...[
              const SizedBox(height: 8),
              FilledButton.icon(
                onPressed: _busy ? null : _confirm,
                icon: const Icon(Icons.check),
                label: Text(
                  widget.isPartner
                      ? 'Uang tunai sudah diterima'
                      : 'Saya sudah bayar tunai',
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
