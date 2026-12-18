import '../../core/supabase_client.dart';
import 'package:flutter/material.dart';
import '../partner/reject_reason.dart';
import 'admin_service.dart';

// Admin > Pembayaran: view payments, confirm manual transfers
// (bank_transfer / e_wallet / qris) and reconcile. Cash confirmation is
// NOT enabled here - owner questions Q-a..Q-d are unanswered, so cash
// payments can be viewed but never confirmed from this module.
class AdminPaymentsPage extends StatefulWidget {
  const AdminPaymentsPage({super.key});
  @override
  State<AdminPaymentsPage> createState() => _AdminPaymentsPageState();
}

class _AdminPaymentsPageState extends State<AdminPaymentsPage> {
  List<Map<String, dynamic>> _payments = [];
  // Klaim setor biaya layanan tunai menunggu konfirmasi (0077).
  List<Map<String, dynamic>> _deposits = [];
  String? _depositsError;
  bool _loading = true;
  String _filter = 'all';
  static const statuses = ['unpaid', 'pending', 'paid', 'failed', 'refunded', 'expired'];

  @override
  void initState() { super.initState(); _load(); }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final rows = await AdminApi.list('payments', order: 'created_at');
      if (mounted) setState(() { _payments = rows; _loading = false; });
    } catch (e) {
      if (mounted) { setState(() => _loading = false); adminSnack(context, 'Gagal memuat pembayaran: $e', error: true); }
    }
    await _loadDeposits();
  }

  Future<void> _loadDeposits() async {
    try {
      final rows = await SewaanSupabase.client
          .from('service_fee_deposits')
          .select('id, amount, status, claimed_at, created_at, '
              'bookings(booking_code), partner_profiles(display_name)')
          .eq('status', 'claimed')
          .order('claimed_at');
      if (!mounted) return;
      setState(() {
        _deposits = (rows as List)
            .map((e) => Map<String, dynamic>.from(e as Map))
            .toList();
        _depositsError = null;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _depositsError = 'Klaim setor belum bisa dimuat: $e');
    }
  }

  String _depositPartner(Map<String, dynamic> d) =>
      ((d['partner_profiles'] as Map?)?['display_name'] as String?) ?? '-';
  String _depositBooking(Map<String, dynamic> d) =>
      ((d['bookings'] as Map?)?['booking_code'] as String?) ?? '-';

  Widget _depositsSection() {
    if (_depositsError != null) {
      return Card(
        margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
        child: ListTile(
          title: const Text('Setor biaya layanan'),
          subtitle: Text(_depositsError!),
          trailing: TextButton(onPressed: _loadDeposits, child: const Text('Coba lagi')),
        ),
      );
    }
    if (_deposits.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
          child: Text(
            'Setor biaya layanan menunggu konfirmasi (${_deposits.length})',
            style: Theme.of(context).textTheme.titleMedium,
          ),
        ),
        const Padding(
          padding: EdgeInsets.symmetric(horizontal: 16),
          child: Text(
            'Mitra mengaku sudah menyetor biaya layanan tunai lewat '
            'QRIS. Periksa mutasi QRIS SEWAAN dulu, baru konfirmasi.',
          ),
        ),
        for (final d in _deposits)
          Card(
            margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
            child: ListTile(
              title: Text('${idr(adminNum(d, 'amount'))} \u2022 ${_depositPartner(d)}'),
              subtitle: Text(
                'Pesanan ${_depositBooking(d)} \u2022 diklaim '
                '${adminDate(adminStr(d, 'claimed_at'))}',
              ),
              trailing: Wrap(
                spacing: 4,
                children: [
                  TextButton(
                    onPressed: () => _rejectDeposit(d),
                    child: const Text('Tolak'),
                  ),
                  FilledButton(
                    onPressed: () => _confirmDeposit(d),
                    child: const Text('Konfirmasi'),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }

  Future<void> _confirmDeposit(Map<String, dynamic> d) async {
    if (!await adminConfirm(
      context,
      'Konfirmasi setoran?',
      'Tandai setoran ${idr(adminNum(d, 'amount'))} dari '
          '${_depositPartner(d)} (pesanan ${_depositBooking(d)}) '
          'sebagai LUNAS. Pastikan uangnya sudah masuk mutasi QRIS.',
    )) {
      return;
    }
    try {
      await SewaanSupabase.client.rpc(
        'admin_confirm_service_fee_deposit',
        params: {'p_deposit_id': adminStr(d, 'id')},
      );
      if (!mounted) return;
      adminSnack(context, 'Setoran biaya layanan dikonfirmasi lunas');
      _loadDeposits();
    } catch (e) {
      if (mounted) adminSnack(context, 'Gagal: $e', error: true);
    }
  }

  Future<void> _rejectDeposit(Map<String, dynamic> d) async {
    final reason = await askRejectReason(
      context,
      title: 'Tolak klaim setor',
      description:
          'Tagihan kembali ke belum setor dan mitra diberi tahu '
          'alasannya supaya bisa setor ulang.',
      fieldLabel: 'Alasan penolakan (wajib)',
      hint: 'cth: mutasi QRIS belum masuk',
      confirmLabel: 'Tolak Setoran',
    );
    if (reason == null) return;
    try {
      await SewaanSupabase.client.rpc(
        'admin_reject_service_fee_deposit',
        params: {'p_deposit_id': adminStr(d, 'id'), 'p_note': reason},
      );
      if (!mounted) return;
      adminSnack(context, 'Klaim setor ditolak — mitra bisa setor ulang');
      _loadDeposits();
    } catch (e) {
      if (mounted) adminSnack(context, 'Gagal: $e', error: true);
    }
  }

  num get _paidTotal => _payments.where((p) => adminStr(p, 'status') == 'paid').fold<num>(0, (s, p) => s + adminNum(p, 'amount'));
  num get _pendingTotal => _payments.where((p) => adminStr(p, 'status') == 'pending' || adminStr(p, 'status') == 'unpaid').fold<num>(0, (s, p) => s + adminNum(p, 'amount'));

  @override
  Widget build(BuildContext context) {
    final list = _filter == 'all' ? _payments : _payments.where((p) => adminStr(p, 'status') == _filter).toList();
    return Scaffold(
      appBar: AppBar(title: const Text('Pembayaran'), leading: IconButton(icon: const Icon(Icons.arrow_back), onPressed: () => Navigator.of(context).pop())),
      body: Column(children: [
        Padding(padding: const EdgeInsets.all(12), child: Row(children: [
          Expanded(child: Card(child: Padding(padding: const EdgeInsets.all(12), child: Column(children: [const Text('Sudah dibayar'), Text(idr(_paidTotal), style: const TextStyle(fontWeight: FontWeight.bold))])))),
          Expanded(child: Card(child: Padding(padding: const EdgeInsets.all(12), child: Column(children: [const Text('Menunggu'), Text(idr(_pendingTotal), style: const TextStyle(fontWeight: FontWeight.bold))])))),
        ])),
        _depositsSection(),
        SingleChildScrollView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.symmetric(horizontal: 8), child: Row(children: [
          ChoiceChip(label: const Text('Semua'), selected: _filter == 'all', onSelected: (_) => setState(() => _filter = 'all')),
          for (final s in statuses) Padding(padding: const EdgeInsets.only(left: 4), child: ChoiceChip(label: Text(s), selected: _filter == s, onSelected: (_) => setState(() => _filter = s))),
        ])),
        Expanded(child: _loading ? const Center(child: CircularProgressIndicator()) : list.isEmpty ? const Center(child: Text('Tidak ada pembayaran')) : RefreshIndicator(onRefresh: _load, child: ListView.builder(itemCount: list.length, itemBuilder: (ctx, i) {
          final p = list[i];
          return Card(margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 4), child: ListTile(title: Text('${idr(adminNum(p, 'amount'))} \u2022 ${adminStr(p, 'method')}'), subtitle: Text('${adminDate(adminStr(p, 'created_at'))} \u2022 pesanan ${adminStr(p, 'booking_id').isEmpty ? '-' : adminStr(p, 'booking_id').substring(0, 8)}'), trailing: Chip(label: Text(adminStr(p, 'status'))), onTap: () => _showDetail(p)));
        }))),
      ]),
    );
  }

  Future<void> _showDetail(Map<String, dynamic> p) async {
    final isCash = adminStr(p, 'method') == 'cash';
    final canConfirm = !isCash && (adminStr(p, 'status') == 'pending' || adminStr(p, 'status') == 'unpaid');
    await showDialog<void>(context: context, builder: (ctx) => AlertDialog(
      title: Text('Pembayaran ${idr(adminNum(p, 'amount'))}'),
      content: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('Metode: ${adminStr(p, 'method')}'),
        Text('Status: ${adminStr(p, 'status')}'),
        Text('Pesanan: ${adminStr(p, 'booking_id')}'),
        Text('Gateway: ${adminStr(p, 'gateway')}'),
        Text('Ref: ${adminStr(p, 'gateway_ref')}'),
        Text('Bukti transfer: ${adminStr(p, 'proof_storage_path').isEmpty ? '-' : adminStr(p, 'proof_storage_path')}'),
        Text('Dibuat: ${adminDate(adminStr(p, 'created_at'))}'),
        Text('Dibayar: ${adminDate(adminStr(p, 'paid_at'))}'),
        if (isCash) Padding(padding: const EdgeInsets.only(top: 8), child: Text('Konfirmasi tunai dua pihak (0042): mitra ${adminStr(p, 'cash_partner_confirmed_at').isEmpty ? 'belum' : 'sudah'} konfirmasi, pelanggan ${adminStr(p, 'cash_customer_confirmed_at').isEmpty ? 'belum' : 'sudah'} konfirmasi.${adminStr(p, 'cash_admin_note').isEmpty ? '' : ' Ditandai Lunas manual oleh admin: ${adminStr(p, 'cash_admin_note')} (${adminDate(adminStr(p, 'cash_admin_marked_at'))}).'}')),
        if (!isCash) const Padding(padding: EdgeInsets.only(top: 8), child: Text('Konfirmasi hanya untuk transfer manual (bank transfer / e-wallet / QRIS) setelah dana terverifikasi di rekening.', style: TextStyle(fontSize: 12, color: Colors.grey))),
      ])),
      actions: [
        TextButton(onPressed: () => Navigator.of(ctx).pop(), child: const Text('Tutup')),
        if (canConfirm) TextButton(onPressed: () async {
          // Phase 28: alasan WAJIB — dulu dialog hanya Ya/Batal dan
          // rejectPayment selalu mengirim note default generik
          // ('Pembayaran ditolak oleh admin'), jadi jejak mencatat
          // alasan generik, bukan alasan asli. Batal di dialog =
          // tidak ada penolakan. Satu dialog saja: deskripsi di atas
          // menjelaskan akibatnya, tombol Tolak Pembayaran adalah
          // konfirmasinya.
          final reason = await askRejectReason(
            context,
            title: 'Tolak pembayaran',
            description:
                'Pembayaran ditandai gagal (failed) dan pesanan dibatalkan. Mitra dan pelanggan diberi tahu.',
            fieldLabel: 'Alasan penolakan (wajib)',
            hint: 'cth: bukti tidak valid',
            confirmLabel: 'Tolak Pembayaran',
          );
          if (reason == null) return;
          try {
            final res = await AdminApi.rejectPayment(
              adminStr(p, 'id'),
              note: reason,
            );
            if (ctx.mounted) Navigator.of(ctx).pop();
            // Laporkan dengan jujur apakah pesanan ikut dibatalkan.
            if (res['booking_cancelled'] == true) {
              adminSnack(context, 'Pembayaran ditolak — pesanan dibatalkan');
            } else {
              adminSnack(context, 'Pembayaran ditolak. ${res['booking_note'] ?? 'Pesanan tidak berubah.'}');
            }
            _load();
          } catch (e) { adminSnack(context, 'Gagal: $e', error: true); }
        }, child: const Text('Tolak')),
        if (canConfirm) FilledButton(onPressed: () async {
          if (!await adminConfirm(context, 'Konfirmasi pembayaran?', 'Tandai pembayaran ${idr(adminNum(p, 'amount'))} sebagai LUNAS. Pastikan dana sudah masuk.')) return;
          try { await AdminApi.confirmManualPayment(adminStr(p, 'id')); if (ctx.mounted) Navigator.of(ctx).pop(); adminSnack(context, 'Pembayaran dikonfirmasi lunas'); _load(); } catch (e) { adminSnack(context, 'Gagal: $e', error: true); }
        }, child: const Text('Konfirmasi lunas')),
        if (isCash && adminStr(p, 'status') != 'paid') FilledButton(onPressed: () async {
          final note = await askRejectReason(
            context,
            title: 'Tandai Lunas manual',
            description: 'Untuk sengketa/keadaan khusus. Tercatat siapa dan kapan. Pesanan harus tunai dan selesai.',
            fieldLabel: 'Catatan (wajib)',
            hint: 'cth: sengketa diputuskan, uang terbukti diterima',
            confirmLabel: 'Tandai Lunas',
          );
          if (note == null) return;
          try {
            await SewaanSupabase.client.rpc('admin_mark_cash_paid', params: {'p_booking_id': adminStr(p, 'booking_id'), 'p_note': note});
            if (ctx.mounted) Navigator.of(ctx).pop();
            adminSnack(context, 'Ditandai Lunas manual');
            _load();
          } catch (e) { adminSnack(context, 'Gagal: $e', error: true); }
        }, child: const Text('Tandai Lunas manual')),
      ],
    ));
  }
}
