import 'package:flutter/material.dart';
import 'admin_service.dart';

// Admin > Kategori: CRUD kategori & subkategori (subkategori = kategori
// dengan parent_id) dan patokan harga per layanan (services.base_price).
// base_price adalah harga acuan yang tampil di detail layanan; mitra
// tetap menentukan harganya sendiri di partner_services.
class AdminCategoriesPage extends StatefulWidget {
  const AdminCategoriesPage({super.key});
  @override
  State<AdminCategoriesPage> createState() => _AdminCategoriesPageState();
}

class _AdminCategoriesPageState extends State<AdminCategoriesPage> with SingleTickerProviderStateMixin {
  late final TabController _tab = TabController(length: 2, vsync: this);
  List<Map<String, dynamic>> _cats = [];
  List<Map<String, dynamic>> _services = [];
  bool _loading = true;

  @override
  void initState() { super.initState(); _load(); }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final cats = await AdminApi.list('categories', order: 'sort_order', ascending: true);
      final svc = await AdminApi.list('services', order: 'name', ascending: true);
      if (mounted) setState(() { _cats = cats; _services = svc; _loading = false; });
    } catch (e) {
      if (mounted) { setState(() => _loading = false); adminSnack(context, 'Gagal memuat. Periksa internet Anda.', error: true); }
    }
  }

  String _catName(String id) {
    final c = _cats.where((e) => adminStr(e, 'id') == id);
    return c.isEmpty ? '-' : adminStr(c.first, 'name');
  }

  @override
  Widget build(BuildContext context) {
    final tops = _cats.where((c) => adminStr(c, 'parent_id').isEmpty).toList();
    return Scaffold(
      appBar: AppBar(title: const Text('Kategori & Patokan Harga'), leading: IconButton(icon: const Icon(Icons.arrow_back), onPressed: () => Navigator.of(context).pop()), bottom: TabBar(controller: _tab, tabs: const [Tab(text: 'Kategori'), Tab(text: 'Patokan Harga')])),
      floatingActionButton: FloatingActionButton.extended(onPressed: () => _editCategory(null), icon: const Icon(Icons.add), label: const Text('Tambah kategori')),
      body: _loading ? const Center(child: CircularProgressIndicator()) : TabBarView(controller: _tab, children: [
        RefreshIndicator(onRefresh: _load, child: ListView(children: [
          for (final top in tops) ...[
            ListTile(title: Text(adminStr(top, 'name'), style: const TextStyle(fontWeight: FontWeight.bold)), subtitle: Text('slug: ${adminStr(top, 'slug')} \u2022 urutan ${adminNum(top, 'sort_order')}'), trailing: Row(mainAxisSize: MainAxisSize.min, children: [if (top['is_active'] == false) const Chip(label: Text('Nonaktif')), IconButton(icon: const Icon(Icons.edit), onPressed: () => _editCategory(top))]), onTap: () => _editCategory(top)),
            for (final sub in _cats.where((c) => adminStr(c, 'parent_id') == adminStr(top, 'id')))
              ListTile(contentPadding: const EdgeInsets.only(left: 32, right: 16), leading: const Icon(Icons.subdirectory_arrow_right), title: Text(adminStr(sub, 'name')), subtitle: Text('Subkategori \u2022 slug: ${adminStr(sub, 'slug')}'), trailing: Row(mainAxisSize: MainAxisSize.min, children: [if (sub['is_active'] == false) const Chip(label: Text('Nonaktif')), IconButton(icon: const Icon(Icons.edit), onPressed: () => _editCategory(sub))]), onTap: () => _editCategory(sub)),
          ],
          const Padding(padding: EdgeInsets.all(12), child: Text('Subkategori adalah kategori dengan induk. Nonaktifkan kategori untuk menyembunyikannya dari pelanggan.', style: TextStyle(color: Colors.grey))),
        ])),
        RefreshIndicator(onRefresh: _load, child: ListView.builder(itemCount: _services.length, itemBuilder: (ctx, i) {
          final s = _services[i];
          return Card(margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 4), child: ListTile(title: Text(adminStr(s, 'name')), subtitle: Text('${_catName(adminStr(s, 'category_id'))} \u2022 ${adminStr(s, 'unit_text')}'), trailing: Row(mainAxisSize: MainAxisSize.min, children: [Text(idr(adminNum(s, 'base_price')), style: const TextStyle(fontWeight: FontWeight.bold)), IconButton(icon: const Icon(Icons.edit), onPressed: () => _editPrice(s))]), onTap: () => _editPrice(s)));
        })),
      ]),
    );
  }

  Future<void> _editCategory(Map<String, dynamic>? c) async {
    final nameC = TextEditingController(text: adminStr(c ?? {}, 'name'));
    final slugC = TextEditingController(text: adminStr(c ?? {}, 'slug'));
    final descC = TextEditingController(text: adminStr(c ?? {}, 'description'));
    final sortC = TextEditingController(text: c == null ? '0' : adminNum(c, 'sort_order').toString());
    String? parent = adminStr(c ?? {}, 'parent_id');
    if (parent.isEmpty) parent = null;
    bool active = c == null ? true : c['is_active'] != false;
    final tops = _cats.where((e) => adminStr(e, 'parent_id').isEmpty && adminStr(e, 'id') != adminStr(c ?? {}, 'id')).toList();
    await showDialog<void>(context: context, builder: (ctx) => StatefulBuilder(builder: (ctx, setD) => AlertDialog(
      title: Text(c == null ? 'Tambah kategori' : 'Ubah kategori'),
      content: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [
        TextField(controller: nameC, decoration: const InputDecoration(labelText: 'Nama')), TextField(controller: slugC, decoration: const InputDecoration(labelText: 'Slug (unik, contoh: bersih-rumah)')),
        TextField(controller: descC, decoration: const InputDecoration(labelText: 'Deskripsi')), TextField(controller: sortC, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Urutan tampil')),
        DropdownButton<String?>(value: parent, isExpanded: true, hint: const Text('Induk (kosong = kategori utama)'), items: [const DropdownMenuItem<String?>(value: null, child: Text('Tanpa induk (kategori utama)')), for (final t in tops) DropdownMenuItem<String?>(value: adminStr(t, 'id'), child: Text(adminStr(t, 'name')))], onChanged: (v) => setD(() => parent = v)),
        SwitchListTile(title: const Text('Aktif'), value: active, onChanged: (v) => setD(() => active = v)),
      ])),
      actions: [TextButton(onPressed: () => Navigator.of(ctx).pop(), child: const Text('Batal')), FilledButton(onPressed: () async {
        // Slug otomatis dibersihkan: huruf kecil, spasi dan
        // garis miring menjadi tanda hubung.
        var cleanSlug = slugC.text.trim().toLowerCase()
            .replaceAll(RegExp(r'[^a-z0-9]+'), '-')
            .replaceAll(RegExp(r'^-+|-+$'), '');
        if (cleanSlug.isEmpty) {
          cleanSlug = nameC.text.trim().toLowerCase()
              .replaceAll(RegExp(r'[^a-z0-9]+'), '-')
              .replaceAll(RegExp(r'^-+|-+$'), '');
        }
        final values = <String, dynamic>{'name': nameC.text.trim(), 'slug': cleanSlug, 'description': descC.text.trim(), 'sort_order': int.tryParse(sortC.text) ?? 0, 'is_active': active, 'parent_id': parent};
        if (values['name'] == '' || cleanSlug == '') { adminSnack(context, 'Nama wajib diisi', error: true); return; }
        try { if (c == null) { await AdminApi.insert('categories', values); } else { await AdminApi.update('categories', adminStr(c, 'id'), values); } if (ctx.mounted) Navigator.of(ctx).pop(); adminSnack(context, 'Kategori disimpan (slug: $cleanSlug)'); _load(); } catch (e) {
          final text = e.toString();
          if (text.contains('23505') || text.contains('duplicate key')) {
            adminSnack(context, 'Slug "$cleanSlug" sudah dipakai kategori lain. Coba slug unik, misalnya "$cleanSlug-2".', error: true);
          } else {
            adminSnack(context, 'Gagal menyimpan. Periksa internet Anda, lalu coba lagi.', error: true);
          }
        }
      }, child: const Text('Simpan'))],
    )));
  }

  Future<void> _editPrice(Map<String, dynamic> s) async {
    final priceC = TextEditingController(text: adminNum(s, 'base_price').toInt().toString());
    bool active = s['is_active'] != false;
    await showDialog<void>(context: context, builder: (ctx) => StatefulBuilder(builder: (ctx, setD) => AlertDialog(
      title: Text('Patokan harga: ${adminStr(s, 'name')}'),
      content: Column(mainAxisSize: MainAxisSize.min, children: [
        const Text('Harga acuan ini tampil di detail layanan sebagai referensi. Mitra tetap menentukan harga jualnya sendiri.', style: TextStyle(fontSize: 12, color: Colors.grey)),
        TextField(controller: priceC, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Harga acuan (Rp)', prefixText: 'Rp ')),
        SwitchListTile(title: const Text('Layanan aktif'), value: active, onChanged: (v) => setD(() => active = v)),
      ]),
      actions: [TextButton(onPressed: () => Navigator.of(ctx).pop(), child: const Text('Batal')), FilledButton(onPressed: () async {
        final v = int.tryParse(priceC.text.replaceAll(RegExp(r'[^0-9]'), ''));
        if (v == null) { adminSnack(context, 'Harga tidak valid', error: true); return; }
        try { await AdminApi.update('services', adminStr(s, 'id'), {'base_price': v, 'is_active': active}); if (ctx.mounted) Navigator.of(ctx).pop(); adminSnack(context, 'Patokan harga disimpan'); _load(); } catch (e) { adminSnack(context, 'Gagal menyimpan. Periksa internet Anda, lalu coba lagi.', error: true); }
      }, child: const Text('Simpan'))],
    )));
  }
}
