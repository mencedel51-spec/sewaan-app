import 'dart:convert';
import 'package:flutter/material.dart';
import 'admin_service.dart';

// Admin > Pendaftaran Mitra: open/close partner registration per category
// per region (kota), stored in platform_settings key 'partner_registration'
// as JSON {categoryId: {kota: true/false}}. No new migration needed.
// Active partners per category per region are computed from approved
// partner_profiles + partner_services + service_areas.
class AdminRegistrationPage extends StatefulWidget {
  const AdminRegistrationPage({super.key});
  @override
  State<AdminRegistrationPage> createState() => _AdminRegistrationPageState();
}

class _AdminRegistrationPageState extends State<AdminRegistrationPage> {
  List<Map<String, dynamic>> _cats = [];
  List<Map<String, dynamic>> _services = [];
  List<Map<String, dynamic>> _partnerServices = [];
  List<Map<String, dynamic>> _profiles = [];
  List<Map<String, dynamic>> _areas = [];
  Map<String, dynamic> _rules = {};
  bool _loading = true;
  String? _selCat;
  String? _selKota;
  bool _open = true;
  final _kotaC = TextEditingController();

  @override
  void initState() { super.initState(); _load(); }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final cats = await AdminApi.list('categories', order: 'sort_order', ascending: true);
      final services = await AdminApi.list('services', order: 'name', ascending: true);
      final ps = await AdminApi.list('partner_services', order: 'created_at');
      final profs = await AdminApi.list('partner_profiles', order: 'created_at');
      final areas = await AdminApi.list('service_areas', order: 'kota', ascending: true);
      final raw = await AdminApi.loadSetting('partner_registration');
      if (mounted) setState(() { _cats = cats; _services = services; _partnerServices = ps; _profiles = profs; _areas = areas; _rules = AdminApi.decodeJsonSetting(raw); _loading = false; });
    } catch (e) {
      if (mounted) { setState(() => _loading = false); adminSnack(context, 'Gagal memuat: $e', error: true); }
    }
  }

  List<String> get _kotas { final s = <String>{}; for (final a in _areas) { final k = adminStr(a, 'kota'); if (k.isNotEmpty) s.add(k); } return s.toList()..sort(); }
  String _catName(String id) { final c = _cats.where((e) => adminStr(e, 'id') == id); return c.isEmpty ? id : adminStr(c.first, 'name'); }
  bool _isOpen(String catId, String kota) { final r = _rules[catId]; if (r is Map) { final v = r[kota]; if (v is bool) return v; } return true; }

  int _activeCount(String catId, String kota) {
    final svcIds = _services.where((s) => adminStr(s, 'category_id') == catId).map((s) => adminStr(s, 'id')).toSet();
    final partnerIds = _partnerServices.where((ps) => svcIds.contains(adminStr(ps, 'service_id'))).map((ps) => adminStr(ps, 'partner_id')).toSet();
    var count = 0;
    for (final p in _profiles) {
      if (adminStr(p, 'status') != 'approved') continue;
      final uid = adminStr(p, 'user_id');
      final pid = adminStr(p, 'id');
      if (!partnerIds.contains(uid) && !partnerIds.contains(pid)) continue;
      final inKota = _areas.any((a) => (adminStr(a, 'partner_id') == uid || adminStr(a, 'partner_id') == pid) && adminStr(a, 'kota') == kota);
      if (inKota) count++;
    }
    return count;
  }

  Future<void> _saveRule() async {
    final cat = _selCat;
    final kota = _selKota ?? _kotaC.text.trim();
    if (cat == null || kota.isEmpty) { adminSnack(context, 'Pilih kategori dan wilayah (kampung)', error: true); return; }
    final rules = Map<String, dynamic>.from(_rules);
    final perCat = Map<String, dynamic>.from(rules[cat] is Map ? rules[cat] as Map : {});
    perCat[kota] = _open;
    rules[cat] = perCat;
    try { await AdminApi.saveSetting('partner_registration', jsonEncode(rules)); setState(() => _rules = rules); adminSnack(context, 'Pendaftaran ${_catName(cat)} di $kota ${_open ? 'dibuka' : 'ditutup'}'); } catch (e) { adminSnack(context, 'Gagal menyimpan: $e', error: true); }
  }

  @override
  Widget build(BuildContext context) {
    final tops = _cats.where((c) => adminStr(c, 'parent_id').isEmpty).toList();
    final kotas = _kotas;
    return Scaffold(
      appBar: AppBar(title: const Text('Pendaftaran Mitra'), leading: IconButton(icon: const Icon(Icons.arrow_back), onPressed: () => Navigator.of(context).pop())),
      body: _loading ? const Center(child: CircularProgressIndicator()) : RefreshIndicator(onRefresh: _load, child: ListView(padding: const EdgeInsets.all(12), children: [
        Text('Buka / tutup pendaftaran mitra per kategori per wilayah (kampung). Tanpa aturan, pendaftaran dianggap terbuka.', style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant)),
        const SizedBox(height: 12),
        DropdownButton<String>(value: _selCat, isExpanded: true, hint: const Text('Pilih kategori'), items: [for (final c in tops) DropdownMenuItem(value: adminStr(c, 'id'), child: Text(adminStr(c, 'name')))], onChanged: (v) => setState(() => _selCat = v)),
        DropdownButton<String>(value: _selKota, isExpanded: true, hint: const Text('Pilih wilayah (kampung)'), items: [for (final k in kotas) DropdownMenuItem(value: k, child: Text(k))], onChanged: (v) => setState(() => _selKota = v)),
        TextField(controller: _kotaC, decoration: const InputDecoration(labelText: 'Atau ketik kampung baru', hintText: 'contoh: Kampung Sewan')),
        SwitchListTile(title: const Text('Pendaftaran dibuka'), value: _open, onChanged: (v) => setState(() => _open = v)),
        FilledButton(onPressed: _saveRule, child: const Text('Simpan aturan')),
        const SizedBox(height: 16), const Text('Mitra aktif per kategori per wilayah', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
        for (final c in tops) for (final k in kotas) ListTile(title: Text('${adminStr(c, 'name')} \u2022 $k'), trailing: Chip(label: Text(_isOpen(adminStr(c, 'id'), k) ? 'Buka' : 'Tutup')), subtitle: Text('${_activeCount(adminStr(c, 'id'), k)} mitra aktif disetujui')),
        if (kotas.isEmpty) const Text('Belum ada wilayah layanan (service_areas) di data.'),
      ])),
    );
  }
}
