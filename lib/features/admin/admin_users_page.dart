import 'package:flutter/material.dart';
import 'admin_service.dart';

// Admin > Pengguna: list accounts, detail, change role via the
// admin-set-role Edge Function, toggle active status. Never UPDATEs
// users.role directly (users_role_guard trigger rejects it).
class AdminUsersPage extends StatefulWidget {
  const AdminUsersPage({super.key});
  @override
  State<AdminUsersPage> createState() => _AdminUsersPageState();
}

class _AdminUsersPageState extends State<AdminUsersPage> {
  List<Map<String, dynamic>> _users = [];
  Map<String, Map<String, dynamic>> _partners = {};
  bool _loading = true;
  String _query = '';
  String _filter = 'all';

  @override
  void initState() { super.initState(); _load(); }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final users = await AdminApi.list('users', order: 'created_at');
      final profs = await AdminApi.list('partner_profiles', order: 'created_at');
      final map = <String, Map<String, dynamic>>{};
      for (final p in profs) { map[adminStr(p, 'user_id')] = p; }
      if (mounted) setState(() { _users = users; _partners = map; _loading = false; });
    } catch (e) {
      if (mounted) { setState(() => _loading = false); adminSnack(context, 'Gagal memuat pengguna: $e', error: true); }
    }
  }

  List<Map<String, dynamic>> get _filtered {
    var list = _users;
    if (_filter == 'partner') list = list.where((u) => _partners.containsKey(adminStr(u, 'id'))).toList();
    if (_filter == 'customer') list = list.where((u) => !_partners.containsKey(adminStr(u, 'id'))).toList();
    if (_filter == 'inactive') list = list.where((u) => u['is_active'] == false).toList();
    if (_query.isNotEmpty) {
      final q = _query.toLowerCase();
      list = list.where((u) => (adminStr(u, 'full_name') + adminStr(u, 'email') + adminStr(u, 'phone')).toLowerCase().contains(q)).toList();
    }
    return list;
  }

  @override
  Widget build(BuildContext context) {
    final list = _filtered;
    return Scaffold(
      appBar: AppBar(title: const Text('Pengguna'), leading: IconButton(icon: const Icon(Icons.arrow_back), onPressed: () => Navigator.of(context).pop())),
      body: Column(children: [
        Padding(padding: const EdgeInsets.all(12), child: TextField(decoration: const InputDecoration(prefixIcon: Icon(Icons.search), hintText: 'Cari nama, email, atau telepon', border: OutlineInputBorder()), onChanged: (v) => setState(() => _query = v))),
        SingleChildScrollView(scrollDirection: Axis.horizontal, child: Row(children: [
          for (final f in [('all', 'Semua'), ('partner', 'Mitra'), ('customer', 'Pelanggan'), ('inactive', 'Nonaktif')])
            Padding(padding: const EdgeInsets.symmetric(horizontal: 4), child: ChoiceChip(label: Text(f.$2), selected: _filter == f.$1, onSelected: (_) => setState(() => _filter = f.$1))),
        ])),
        Expanded(child: _loading ? const Center(child: CircularProgressIndicator()) : list.isEmpty ? const Center(child: Text('Tidak ada pengguna')) : RefreshIndicator(onRefresh: _load, child: ListView.builder(itemCount: list.length, itemBuilder: (ctx, i) {
          final u = list[i];
          final p = _partners[adminStr(u, 'id')];
          return Card(margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 4), child: ListTile(leading: CircleAvatar(child: Text(adminStr(u, 'full_name').isEmpty ? '?' : adminStr(u, 'full_name')[0])), title: Text(adminStr(u, 'full_name').isEmpty ? adminStr(u, 'email') : adminStr(u, 'full_name')), subtitle: Text([adminStr(u, 'email'), adminStr(u, 'phone')].where((e) => e.isNotEmpty).join(' \u2022 ')), trailing: Row(mainAxisSize: MainAxisSize.min, children: [if (p != null) Chip(label: Text(adminStr(p, 'status').isEmpty ? 'Mitra' : 'Mitra: ${adminStr(p, 'status')}')), if (u['is_active'] == false) const Chip(label: Text('Nonaktif'))]), onTap: () => _showDetail(u, p)));
        }))),
      ]),
    );
  }

  Future<void> _showDetail(Map<String, dynamic> u, Map<String, dynamic>? p) async {
    final initialRole = p != null ? 'partner' : 'customer';
    String role = initialRole;
    final initialActive = u['is_active'] != false;
    bool active = initialActive;
    await showDialog<void>(context: context, builder: (ctx) {
      return StatefulBuilder(builder: (ctx, setD) => AlertDialog(
        title: Text(adminStr(u, 'full_name').isEmpty ? 'Detail pengguna' : adminStr(u, 'full_name')),
        content: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('Email: ${adminStr(u, 'email')}'),
          Text('Telepon: ${adminStr(u, 'phone')}'),
          Text('ID: ${adminStr(u, 'id')}'),
          Text('Terdaftar: ${adminDate(adminStr(u, 'created_at'))}'),
          if (p != null) ...[const SizedBox(height: 8), Text('Mitra: ${adminStr(p, 'business_name')}'), Text('Status mitra: ${adminStr(p, 'status')}'), Text('Pekerjaan selesai: ${adminNum(p, 'total_jobs')}'), Text('Rating: ${adminNum(p, 'rating_avg')} (${adminNum(p, 'rating_count')} ulasan)')],
          const SizedBox(height: 12),
          const Text('Peran (lewat Edge Function admin-set-role):', style: TextStyle(fontWeight: FontWeight.bold)),
          DropdownButton<String>(value: role, isExpanded: true, items: const [DropdownMenuItem(value: 'customer', child: Text('Pelanggan')), DropdownMenuItem(value: 'partner', child: Text('Mitra')), DropdownMenuItem(value: 'admin', child: Text('Admin'))], onChanged: (v) { if (v != null) setD(() => role = v); }),
          SwitchListTile(title: const Text('Akun aktif'), value: active, onChanged: (v) => setD(() => active = v)),
          const Text('Peran efektif tersimpan di metadata akun (bukan kolom users.role yang selalu customer); perubahan peran tidak pernah memakai UPDATE langsung.', style: TextStyle(fontSize: 12, color: Colors.grey)),
        ])),
        actions: [TextButton(onPressed: () => Navigator.of(ctx).pop(), child: const Text('Tutup')), FilledButton(onPressed: () async {
          final plan = adminUserSavePlan(
            initialRole: initialRole,
            role: role,
            initialActive: initialActive,
            active: active,
          );
          if (!plan.updateActive && !plan.changeRole) {
            if (ctx.mounted) Navigator.of(ctx).pop();
            return;
          }
          // Urutan Phase 24: simpan status akun DULU (jalur ini sudah
          // diizinkan RLS + trigger untuk admin), baru peran. Dulu
          // peran dipanggil duluan dan selalu gagal (Edge Function
          // belum di-deploy) sehingga status tidak pernah tersimpan.
          if (plan.updateActive) {
            try {
              await AdminApi.update('users', adminStr(u, 'id'), {'is_active': active});
            } catch (e) {
              adminSnack(context, 'Gagal memperbarui status akun: $e', error: true);
              return;
            }
          }
          if (plan.changeRole) {
            try {
              await AdminApi.setUserRole(adminStr(u, 'id'), role);
            } catch (e) {
              // Status akun (bila diubah) SUDAH tersimpan di atas.
              // Perubahan peran gagal karena Edge Function
              // admin-set-role belum di-deploy — laporkan apa adanya.
              adminSnack(context, 'Status akun tersimpan, tapi perubahan peran gagal — layanan admin-set-role belum aktif di server.', error: true);
              _load();
              if (ctx.mounted) Navigator.of(ctx).pop();
              return;
            }
          }
          if (ctx.mounted) Navigator.of(ctx).pop();
          adminSnack(context, 'Pengguna diperbarui');
          _load();
        }, child: const Text('Simpan'))],
      ));
    });
  }
}
