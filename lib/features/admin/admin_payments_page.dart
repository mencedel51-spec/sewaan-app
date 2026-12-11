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
