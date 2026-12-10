import 'package:flutter/material.dart';
import 'admin_service.dart';

// Admin > Pengaduan: two-way complaints, confidential handling, written
// Q1-Q6 decision, max 1 appeal per complaint.
class AdminComplaintsPage extends StatefulWidget {
  const AdminComplaintsPage({super.key});
  @override
  State<AdminComplaintsPage> createState() => _AdminComplaintsPageState();
}

class _AdminComplaintsPageState extends State<AdminComplaintsPage> {
  List<Map<String, dynamic>> _items = [];
  Map<String, String> _names = {};
  bool _loading = true;
  String _filter = 'all';
  static const statuses = ['open', 'in_review', 'resolved', 'rejected'];

  @override
  void initState() { super.initState(); _load(); }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final rows = await AdminApi.list('complaints', order: 'created_at');
      final users = await AdminApi.list('users', order: 'created_at');
      final names = <String, String>{};
      for (final u in users) { names[adminStr(u, 'id')] = adminStr(u, 'full_name').isEmpty ? adminStr(u, 'email') : adminStr(u, 'full_name'); }
      if (mounted) setState(() { _items = rows; _names = names; _loading = false; });
    } catch (e) {
      if (mounted) { setState(() => _loading = false); adminSnack(context, 'Gagal memuat pengaduan: $e', error: true); }
    }
  }

  String _who(String id) => _names[id] ?? id;
  bool _appealUsed(Map c) => adminStr(c, 'resolution').contains('Banding: 1/1');

  @override
  Widget build(BuildContext context) {
    final list = _filter == 'all' ? _items : _items.where((c) => adminStr(c, 'status') == _filter).toList();
    return Scaffold(
      appBar: AppBar(title: const Text('Pengaduan'), leading: IconButton(icon: const Icon(Icons.arrow_back), onPressed: () => Navigator.of(context).pop())),
      body: Column(children: [
        const Padding(padding: EdgeInsets.fromLTRB(12, 8, 12, 0), child: Text('Rahasia: identitas pelapor dan terlapor hanya terlihat oleh admin. Jangan sebarkan isi pengaduan ke pihak lain.', style: TextStyle(fontSize: 12, color: Colors.grey))),
        SingleChildScrollView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.all(8), child: Row(children: [
          ChoiceChip(label: const Text('Semua'), selected: _filter == 'all', onSelected: (_) => setState(() => _filter = 'all')),
          for (final s in statuses) Padding(padding: const EdgeInsets.only(left: 4), child: ChoiceChip(label: Text(s), selected: _filter == s, onSelected: (_) => setState(() => _filter = s))),
        ])),
        Expanded(child: _loading ? const Center(child: CircularProgressIndicator()) : list.isEmpty ? const Center(child: Text('Tidak ada pengaduan')) : RefreshIndicator(onRefresh: _load, child: ListView.builder(itemCount: list.length, itemBuilder: (ctx, i) {
          final c = list[i];
          return Card(margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 4), child: ListTile(title: Text('${adminStr(c, 'category')} \u2022 ${_who(adminStr(c, 'filed_by'))}'), subtitle: Text('${adminDate(adminStr(c, 'created_at'))} \u2022 melawan ${_who(adminStr(c, 'against_user_id'))}${_appealUsed(c) ? ' \u2022 banding dipakai' : ''}'), trailing: Chip(label: Text(adminStr(c, 'status'))), onTap: () => _showDetail(c)));
        }))),
      ]),
    );
  }

  Future<void> _showDetail(Map<String, dynamic> c) async {
    final qs = ['Q1 - Apa yang terjadi (fakta)?', 'Q2 - Bukti yang diperiksa?', 'Q3 - Keterangan pelapor?', 'Q4 - Keterangan terlapor?', 'Q5 - Aturan / ketentuan yang berlaku?', 'Q6 - Putusan dan alasannya?'];
    final ctrls = List.generate(6, (_) => TextEditingController());
    String outcome = adminStr(c, 'status') == 'resolved' ? 'resolved' : 'in_review';
    final used = _appealUsed(c);
    await showDialog<void>(context: context, builder: (ctx) => StatefulBuilder(builder: (ctx, setD) => AlertDialog(
      title: Text('Pengaduan ${adminStr(c, 'category')}'),
      content: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('Pelapor: ${_who(adminStr(c, 'filed_by'))}'),
        Text('Terlapor: ${_who(adminStr(c, 'against_user_id'))}'),
        Text('Pesanan: ${adminStr(c, 'booking_id')}'),
        Text('Status: ${adminStr(c, 'status')}'),
        const SizedBox(height: 6), Text('Isi: ${adminStr(c, 'description')}'),
        if (adminStr(c, 'resolution').isNotEmpty) ...[const SizedBox(height: 6), const Text('Putusan sebelumnya:', style: TextStyle(fontWeight: FontWeight.bold)), Text(adminStr(c, 'resolution'))],
        const SizedBox(height: 10), const Text('Putusan tertulis (Q1-Q6):', style: TextStyle(fontWeight: FontWeight.bold)),
        for (var i = 0; i < 6; i++) TextField(controller: ctrls[i], maxLines: 2, decoration: InputDecoration(labelText: qs[i])),
        const SizedBox(height: 8),
        DropdownButton<String>(value: outcome, isExpanded: true, items: const [DropdownMenuItem(value: 'in_review', child: Text('Diproses (in_review)')), DropdownMenuItem(value: 'resolved', child: Text('Selesai (resolved)')), DropdownMenuItem(value: 'rejected', child: Text('Ditolak (rejected)'))], onChanged: (v) { if (v != null) setD(() => outcome = v); }),
        Text(used ? 'Banding sudah dipakai 1x (maksimal 1).' : 'Banding: belum dipakai (maksimal 1x).', style: const TextStyle(fontSize: 12, color: Colors.grey)),
      ])),
      actions: [
        TextButton(onPressed: () => Navigator.of(ctx).pop(), child: const Text('Tutup')),
        if (adminStr(c, 'status') == 'resolved' && !used) TextButton(onPressed: () async {
          try { await AdminApi.update('complaints', adminStr(c, 'id'), {'status': 'in_review', 'resolution': '${adminStr(c, 'resolution')}\nBanding: 1/1 - putusan dibuka kembali untuk banding.'}); if (ctx.mounted) Navigator.of(ctx).pop(); adminSnack(context, 'Banding diterima (1/1), pengaduan dibuka kembali'); _load(); } catch (e) { adminSnack(context, 'Gagal: $e', error: true); }
        }, child: const Text('Terima banding')),
        FilledButton(onPressed: () async {
          final parts = <String>[];
          for (var i = 0; i < 6; i++) { if (ctrls[i].text.trim().isNotEmpty) parts.add('${qs[i]} ${ctrls[i].text.trim()}'); }
          if (parts.isEmpty && outcome != 'in_review') { adminSnack(context, 'Isi minimal satu jawaban Q1-Q6 untuk putusan', error: true); return; }
          final resolution = '${adminStr(c, 'resolution').isEmpty ? '' : '${adminStr(c, 'resolution')}\n'}${parts.join('\n')}';
          try {
            final me = AdminApi.client.auth.currentUser?.id;
            await AdminApi.update('complaints', adminStr(c, 'id'), {'status': outcome, 'resolution': resolution, 'resolved_by': me, 'resolved_at': outcome == 'resolved' || outcome == 'rejected' ? DateTime.now().toIso8601String() : null});
            if (ctx.mounted) Navigator.of(ctx).pop();
            adminSnack(context, 'Putusan disimpan'); _load();
          } catch (e) { adminSnack(context, 'Gagal menyimpan putusan: $e', error: true); }
        }, child: const Text('Simpan putusan')),
      ],
    )));
  }
}
