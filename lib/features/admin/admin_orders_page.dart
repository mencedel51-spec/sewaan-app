import 'package:flutter/material.dart';
import '../../core/date_format.dart';
import 'admin_service.dart';

// Admin > Pesanan: all bookings + status, detail, status timeline.
class AdminOrdersPage extends StatefulWidget {
  const AdminOrdersPage({super.key});
  @override
  State<AdminOrdersPage> createState() => _AdminOrdersPageState();
}

class _AdminOrdersPageState extends State<AdminOrdersPage> {
  List<Map<String, dynamic>> _orders = [];
  Map<String, String> _names = {};
  bool _loading = true;
  String _filter = 'all';
  static const statuses = ['pending', 'accepted', 'rejected', 'cancelled', 'on_the_way', 'in_progress', 'completed', 'disputed'];

  @override
  void initState() { super.initState(); _load(); }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final orders = await AdminApi.list('bookings', order: 'created_at');
      final users = await AdminApi.list('users', order: 'created_at');
      final names = <String, String>{};
      for (final u in users) { names[adminStr(u, 'id')] = adminStr(u, 'full_name').isEmpty ? adminStr(u, 'email') : adminStr(u, 'full_name'); }
      final profs = await AdminApi.list('partner_profiles', order: 'created_at');
      for (final p in profs) { final n = adminStr(p, 'display_name').isNotEmpty ? adminStr(p, 'display_name') : adminStr(p, 'business_name'); names[adminStr(p, 'user_id')] = n; names[adminStr(p, 'id')] = n; }
      if (mounted) setState(() { _orders = orders; _names = names; _loading = false; });
    } catch (e) {
      if (mounted) { setState(() => _loading = false); adminSnack(context, 'Gagal memuat pesanan: $e', error: true); }
    }
  }

  String _who(String id) => (_names[id]?.isNotEmpty ?? false) ? _names[id]! : '(nama belum tercatat)';

  @override
  Widget build(BuildContext context) {
    final list = _filter == 'all' ? _orders : _orders.where((o) => adminStr(o, 'status') == _filter).toList();
    return Scaffold(
      appBar: AppBar(title: const Text('Pesanan'), leading: IconButton(icon: const Icon(Icons.arrow_back), onPressed: () => Navigator.of(context).pop())),
      body: Column(children: [
        SingleChildScrollView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.all(8), child: Row(children: [
          ChoiceChip(label: const Text('Semua'), selected: _filter == 'all', onSelected: (_) => setState(() => _filter = 'all')),
          for (final s in statuses) Padding(padding: const EdgeInsets.only(left: 4), child: ChoiceChip(label: Text(s), selected: _filter == s, onSelected: (_) => setState(() => _filter = s))),
        ])),
        Expanded(child: _loading ? const Center(child: CircularProgressIndicator()) : list.isEmpty ? const Center(child: Text('Tidak ada pesanan')) : RefreshIndicator(onRefresh: _load, child: ListView.builder(itemCount: list.length, itemBuilder: (ctx, i) {
          final o = list[i];
          return Card(margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 4), child: ListTile(title: Text('${_who(adminStr(o, 'customer_id'))} \u2192 ${_who(adminStr(o, 'partner_id'))}'), subtitle: Text('${adminDate(adminStr(o, 'scheduled_at'))} \u2022 ${idr(adminNum(o, 'total_price'))} \u2022 ${labelMetodeBayar(adminStr(o, 'payment_method'))}'), trailing: Chip(label: Text(adminStr(o, 'status'))), onTap: () => _showDetail(o)));
        }))),
      ]),
    );
  }

  Future<void> _showDetail(Map<String, dynamic> o) async {
    List<Map<String, dynamic>> history = [];
    try {
      final res = await AdminApi.client.from('booking_status_history').select().eq('booking_id', adminStr(o, 'id')).order('created_at', ascending: true);
      history = (res as List).map((e) => Map<String, dynamic>.from(e as Map)).toList();
    } catch (_) {}
    if (!mounted) return;
    await showDialog<void>(context: context, builder: (ctx) => AlertDialog(
      title: Text('Pesanan ${adminStr(o, 'id').substring(0, 8)}'),
      content: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('Pelanggan: ${_who(adminStr(o, 'customer_id'))}'),
        Text('Mitra: ${_who(adminStr(o, 'partner_id'))}'),
        Text('Status: ${adminStr(o, 'status')}'),
        Text('Jadwal: ${adminDate(adminStr(o, 'scheduled_at'))}'),
        Text('Alamat: ${adminStr(o, 'address_text').isEmpty ? '(belum diisi)' : adminStr(o, 'address_text')}'),
        Text('Catatan: ${adminStr(o, 'customer_note').isEmpty ? '(tidak ada)' : adminStr(o, 'customer_note')}'),
        Text('Total: ${idr(adminNum(o, 'total_price'))}'),
        Text('Pembayaran: ${labelMetodeBayar(adminStr(o, 'payment_method'))} \u2022 ${adminStr(o, 'payment_status')}'),
        Text('Dibuat: ${adminDate(adminStr(o, 'created_at'))}'),
        if (adminStr(o, 'cancel_reason').isNotEmpty)
          Text('Alasan batal/tolak: ${adminStr(o, 'cancel_reason')}'),
        if (o['cancel_conflict_proven'] == true)
          const Text('Bentrok jadwal: TERBUKTI sistem (tanpa sanksi)'),
        if (o['cancel_needs_admin_review'] == true)
          const Text('PERLU DITINJAU ADMIN: pembatalan/penolakan mitra', style: TextStyle(fontWeight: FontWeight.bold)),
        const SizedBox(height: 12),
        const Text('Linimasa status:', style: TextStyle(fontWeight: FontWeight.bold)),
        if (history.isEmpty) const Text('Belum ada riwayat status.')
        else for (final h in history) ListTile(dense: true, leading: const Icon(Icons.circle, size: 10), title: Text('${adminStr(h, 'from_status')} \u2192 ${adminStr(h, 'to_status')}'), subtitle: Text('${adminDate(adminStr(h, 'created_at'))}${adminStr(h, 'note').isEmpty ? '' : ' \u2022 ${adminStr(h, 'note')}'}')),
      ])),
      actions: [
        if (adminStr(o, 'status') == 'pending')
          FilledButton(
            onPressed: () async {
              await AdminApi.client.from('bookings').update({
                'status': 'cancelled',
                'cancel_reason': 'Dibatalkan admin',
              }).eq('id', adminStr(o, 'id'));
              if (!ctx.mounted) return;
              Navigator.of(ctx).pop();
              _load();
            },
            child: const Text('Batalkan Pesanan'),
          ),
        TextButton(onPressed: () => Navigator.of(ctx).pop(), child: const Text('Tutup')),
      ],
    ));
  }
}
