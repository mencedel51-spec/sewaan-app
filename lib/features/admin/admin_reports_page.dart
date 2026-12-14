import 'package:flutter/material.dart';
import 'admin_service.dart';

// Admin > Laporan: revenue + booking stats + partner stats.
// Partner voucher flag reuses the Verifikasi Mitra rule: min 20 pesanan
// selesai, rating rata-rata >= 4.5, dan 0 pengaduan belum selesai.
class AdminReportsPage extends StatefulWidget {
  const AdminReportsPage({super.key});
  @override
  State<AdminReportsPage> createState() => _AdminReportsPageState();
}

class _AdminReportsPageState extends State<AdminReportsPage> {
  bool _loading = true;
  List<Map<String, dynamic>> _bookings = [];
  List<Map<String, dynamic>> _payments = [];
  List<Map<String, dynamic>> _partners = [];
  List<Map<String, dynamic>> _complaints = [];
  int _userCount = 0;

  @override
  void initState() { super.initState(); _load(); }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final users = await AdminApi.list('users', order: 'created_at');
      final bookings = await AdminApi.list('bookings', order: 'created_at');
      final payments = await AdminApi.list('payments', order: 'created_at');
      final partners = await AdminApi.list('partner_profiles', order: 'created_at');
      final complaints = await AdminApi.list('complaints', order: 'created_at');
      if (mounted) setState(() { _userCount = users.length; _bookings = bookings; _payments = payments; _partners = partners; _complaints = complaints; _loading = false; });
    } catch (e) {
      if (mounted) { setState(() => _loading = false); adminSnack(context, 'Gagal memuat laporan: $e', error: true); }
    }
  }

  int _completedFor(String partnerUserId) => _bookings.where((b) => adminStr(b, 'partner_id') == partnerUserId && adminStr(b, 'status') == 'completed').length;
  int _openComplaintsFor(String partnerUserId) => _complaints.where((c) => adminStr(c, 'against_user_id') == partnerUserId && (adminStr(c, 'status') == 'open' || adminStr(c, 'status') == 'in_review')).length;

  @override
  Widget build(BuildContext context) {
    final paid = _payments.where((p) => adminStr(p, 'status') == 'paid');
    final revenue = paid.fold<num>(0, (s, p) => s + adminNum(p, 'amount'));
    final completed = _bookings.where((b) => adminStr(b, 'status') == 'completed').length;
    final openComp = _complaints.where((c) => adminStr(c, 'status') == 'open' || adminStr(c, 'status') == 'in_review').length;
    final byStatus = <String, int>{};
    for (final b in _bookings) { final s = adminStr(b, 'status'); byStatus[s] = (byStatus[s] ?? 0) + 1; }
    return Scaffold(
      appBar: AppBar(title: const Text('Laporan'), leading: IconButton(icon: const Icon(Icons.arrow_back), onPressed: () => Navigator.of(context).pop())),
      body: _loading ? const Center(child: CircularProgressIndicator()) : RefreshIndicator(onRefresh: _load, child: ListView(padding: const EdgeInsets.all(12), children: [
        Wrap(spacing: 8, runSpacing: 8, children: [
          _stat('Pengguna', '$_userCount'), _stat('Pesanan', '${_bookings.length}'), _stat('Selesai', '$completed'), _stat('Pendapatan (lunas)', idr(revenue)), _stat('Pengaduan terbuka', '$openComp'),
        ]),
        const SizedBox(height: 16), const Text('Pesanan per status', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
        for (final e in byStatus.entries) ListTile(title: Text(e.key), trailing: Text('${e.value}'), dense: true),
        const SizedBox(height: 16), const Text('Statistik mitra', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
        const Text('Layak voucher pilot: min 20 pesanan selesai, rating >= 4.5, 0 pengaduan belum selesai (aturan yang sama dengan Verifikasi Mitra).', style: TextStyle(fontSize: 12, color: Colors.grey)),
        for (final p in _partners) Builder(builder: (ctx) {
          final uid = adminStr(p, 'user_id');
          final done = _completedFor(uid);
          final rating = adminNum(p, 'rating_avg');
          final open = _openComplaintsFor(uid);
          final eligible = done >= 20 && rating >= 4.5 && open == 0;
          return Card(margin: const EdgeInsets.symmetric(vertical: 4), child: ListTile(title: Text(adminStr(p, 'business_name')), subtitle: Text('Selesai: $done \u2022 Rating: $rating (${adminNum(p, 'rating_count')}) \u2022 Keluhan terbuka: $open'), trailing: Chip(label: Text(eligible ? 'Layak voucher pilot' : adminStr(p, 'status'), style: eligible ? const TextStyle(color: Color(0xFF172A35)) : null), backgroundColor: eligible ? Colors.green.shade100 : null)));
        }),
      ])),
    );
  }

  Widget _stat(String label, String value) => SizedBox(width: 160, child: Card(child: Padding(padding: const EdgeInsets.all(12), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(label, style: const TextStyle(fontSize: 12, color: Colors.grey)), Text(value, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16))]))));
}
