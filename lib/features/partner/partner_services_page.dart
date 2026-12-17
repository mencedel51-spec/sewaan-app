// SEWAAN MITRA - Partner services & pricing.
//
// The partner picks services from the shared catalogue (services table)
// and sets their own price per service (partner_services.price). The
// price the partner sets here is the price the consumer app shows for
// that partner. Honest empty states when the catalogue is still empty.

import '../../widgets/panduan_layanan.dart';
import 'package:flutter/material.dart';

import '../../core/money.dart';
import '../../core/result.dart';
import '../../core/supabase_client.dart';
import '../../data/repositories/partner_repository.dart';

class PartnerServicesPage extends StatefulWidget {
  const PartnerServicesPage({super.key});

  @override
  State<PartnerServicesPage> createState() => _PartnerServicesPageState();
}

class _PartnerServicesPageState extends State<PartnerServicesPage> {
  final _repo = PartnerRepository();
  late Future<Result<Map<String, dynamic>?>> _profile;
  Future<Result<List<Map<String, dynamic>>>>? _mine;
  Future<Result<List<Map<String, dynamic>>>>? _catalogue;

  @override
  void initState() {
    super.initState();
    _profile = _repo.myProfile();
  }

  Future<List<Map<String, dynamic>>> _loadCatalogue() async {
    final rows = await SewaanSupabase.client
        .from('services')
        .select('id, name, slug, base_price, unit')
        .order('name', ascending: true)
        .limit(200);
    return List<Map<String, dynamic>>.from(rows as List);
  }

  void _reload(String partnerId) {
    setState(() {
      _mine = _repo.myServices(partnerId);
      _catalogue = _loadCatalogue()
          .then<Result<List<Map<String, dynamic>>>>(Ok.new)
          .catchError((e) => Fail<List<Map<String, dynamic>>>('$e'));
    });
  }

  Future<void> _editPrice(
    String partnerId,
    Map<String, dynamic> row,
  ) async {
    final controller = TextEditingController(
      text: ((row['price'] as num?)?.toInt() ?? 0).toString(),
    );
    final name = ((row['services'] as Map?)?['name'] as String?) ?? 'Layanan';
    final saved = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Harga - $name'),
        content: TextField(
          controller: controller,
          keyboardType: TextInputType.number,
          decoration: const InputDecoration(
            labelText: 'Harga (Rp)',
            hintText: 'contoh: 50000',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Batal'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Simpan'),
          ),
        ],
      ),
    );
    if (saved != true || !mounted) return;
    final price = int.tryParse(controller.text.trim());
    if (price == null || price < 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Harga harus angka rupiah.')), 
      );
      return;
    }
    final r = await _repo.updateService(row['id'] as String, {'price': price});
    if (!mounted) return;
    if (r is Fail<void>) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(r.message)));
    } else {
      _reload(partnerId);
    }
  }

  Future<void> _addService(
    String partnerId,
    List<Map<String, dynamic>> catalogue,
    Set<String> ownedServiceIds,
  ) async {
    String? selectedId;
    final priceController = TextEditingController();
    final available =
        catalogue.where((s) => !ownedServiceIds.contains(s['id'])).toList();
    if (available.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Semua layanan katalog sudah Anda miliki.'),
        ),
      );
      return;
    }
    final saved = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: const Text('Tambah layanan'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              DropdownButtonFormField<String>(
                  isExpanded: true,
                value: selectedId,
                hint: const Text('Pilih layanan'),
                items: [
                  for (final s in available)
                    DropdownMenuItem<String>(
                      value: s['id'] as String,
                      child: Text((s['name'] as String?) ?? '-', overflow: TextOverflow.ellipsis),
                    ),
                ],
                onChanged: (v) => setDialogState(() => selectedId = v),
              ),
              TextField(
                controller: priceController,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                  labelText: 'Harga Anda (Rp)',
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Batal'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Tambah'),
            ),
          ],
        ),
      ),
    );
    if (saved != true || selectedId == null || !mounted) return;
    final price = int.tryParse(priceController.text.trim());
    if (price == null || price < 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Harga harus angka rupiah.')), 
      );
      return;
    }
    final r = await _repo.addService(
      partnerId: partnerId,
      serviceId: selectedId!,
      price: price,
    );
    if (!mounted) return;
    if (r is Fail<String>) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(r.message)));
    } else {
      _reload(partnerId);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Layanan & Harga')),
      body: FutureBuilder<Result<Map<String, dynamic>?>>(
        future: _profile,
        builder: (context, snap) {
          if (snap.connectionState == ConnectionState.waiting) {
            return const Center(child: CircularProgressIndicator());
          }
          final result = snap.data;
          if (result is Fail<Map<String, dynamic>?>) {
            return Center(child: Text(result.message));
          }
          final profile = (result as Ok<Map<String, dynamic>?>?)?.value;
          if (profile == null) {
            return const Center(
              child: Padding(
                padding: EdgeInsets.all(24),
                child: Text('Anda belum terdaftar sebagai mitra.'),
              ),
            );
          }
          final partnerId = profile['id'] as String;
          _mine ??= _repo.myServices(partnerId);
          _catalogue ??= _loadCatalogue()
              .then<Result<List<Map<String, dynamic>>>>(Ok.new)
              .catchError((e) => Fail<List<Map<String, dynamic>>>('$e'));
          return _body(partnerId);
        },
      ),
    );
  }

  Widget _body(String partnerId) {
    return FutureBuilder<Result<List<Map<String, dynamic>>>>(
      future: _mine,
      builder: (context, snap) {
        if (snap.connectionState == ConnectionState.waiting) {
          return const Center(child: CircularProgressIndicator());
        }
        final result = snap.data;
        if (result is Fail<List<Map<String, dynamic>>>) {
          return Center(child: Text(result.message));
        }
        final rows = (result as Ok<List<Map<String, dynamic>>>?)?.value ?? [];
        final owned = rows.map((r) => r['service_id'] as String).toSet();
        return Column(
          children: [
            Expanded(
              child: rows.isEmpty
                  ? FutureBuilder<Result<List<Map<String, dynamic>>>>(
                      future: _catalogue,
                      builder: (context, catSnap) {
                        final cat = catSnap.data;
                        final list =
                            (cat as Ok<List<Map<String, dynamic>>>?)
                                    ?.value ??
                                [];
                        if (catSnap.connectionState ==
                            ConnectionState.waiting) {
                          return const Center(
                              child: CircularProgressIndicator());
                        }
                        return ListView(
                          padding: const EdgeInsets.all(16),
                          children: [
                            const Text(
                              'Anda belum punya layanan. Pilih dari '
                              'katalog ini, lalu atur harga Anda.',
                              textAlign: TextAlign.center,
                            ),
                            const SizedBox(height: 12),
                            if (list.isEmpty)
                              const Text(
                                'Katalog belum terbaca. Tarik layar '
                                'atau ketuk Tambah layanan untuk '
                                'memuat ulang.',
                                textAlign: TextAlign.center,
                              ),
                            for (final svc in list)
                              Card(
                                child: ListTile(
                                  title: Text('${svc['name']}'),
                                  subtitle: Text(
                                      'Patokan ${formatRupiah((svc['base_price'] as num?)?.toInt() ?? 0)}'),
                                  trailing: const Icon(Icons.add),
                                  onTap: () =>
                                      _addService(partnerId, list, owned),
                                ),
                              ),
                          ],
                        );
                      },
                    )
                  : ListView.builder(
                      itemCount: rows.length,
                      itemBuilder: (context, i) {
                        final row = rows[i];
                        final service = row['services'] as Map?;
                        final name =
                            (service?['name'] as String?) ?? 'Layanan';
                        final price = (row['price'] as num?)?.toInt() ?? 0;
                        final available = row['is_available'] == true;
                        return Card(
                          margin: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 6,
                          ),
                          child: ListTile(
                            title: Text(name),
                            subtitle: Text(
                              '${formatRupiah(price)}'
                              '${service?['unit'] != null ? ' / ${service!['unit']}' : ''}',
                            ),
                            trailing: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Switch(
                                  value: available,
                                  onChanged: (v) async {
                                    final r = await _repo.updateService(
                                      row['id'] as String,
                                      {'is_available': v},
                                    );
                                    if (!context.mounted) return;
                                    if (r is Fail<void>) {
                                      ScaffoldMessenger.of(context)
                                          .showSnackBar(
                                        SnackBar(content: Text(r.message)),
                                      );
                                    } else {
                                      _reload(partnerId);
                                    }
                                  },
                                ),
                                IconButton(
                                  icon: const Icon(Icons.menu_book),
                                  tooltip: 'Panduan Mitra',
                                  onPressed: () => showDialog<void>(
                                    context: context,
                                    builder: (ctx) => AlertDialog(
                                      content: SingleChildScrollView(
                                        child: PanduanLayanan(
                                          serviceName: name,
                                          mitra: true,
                                        ),
                                      ),
                                      actions: [
                                        TextButton(
                                          onPressed: () =>
                                              Navigator.of(ctx).pop(),
                                          child: const Text('Tutup'),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                                IconButton(
                                  icon: const Icon(Icons.edit),
                                  tooltip: 'Ubah harga',
                                  onPressed: () => _editPrice(partnerId, row),
                                ),
                                IconButton(
                                  icon: const Icon(Icons.delete),
                                  tooltip: 'Hapus layanan',
                                  onPressed: () async {
                                    final r = await _repo.removeService(
                                      row['id'] as String,
                                    );
                                    if (!context.mounted) return;
                                    ScaffoldMessenger.of(context)
                                        .showSnackBar(
                                      SnackBar(
                                        content: Text(
                                          r is Fail<String>
                                              ? r.message
                                              : (r.value ?? 'Selesai.'),
                                        ),
                                      ),
                                    );
                                    if (r is! Fail<String>) {
                                      _reload(partnerId);
                                    }
                                  },
                                ),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
            ),
            Padding(
              padding: const EdgeInsets.all(16),
              child: FutureBuilder<Result<List<Map<String, dynamic>>>>(
                future: _catalogue,
                builder: (context, catSnap) {
                  final cat = catSnap.data;
                  final list =
                      (cat as Ok<List<Map<String, dynamic>>>?)?.value ?? [];
                  return SizedBox(
                    width: double.infinity,
                    child: FilledButton.icon(
                      icon: const Icon(Icons.add),
                      label: const Text('Tambah layanan'),
                      onPressed: () {
                        if (list.isEmpty) {
                          _reload(partnerId);
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(
                              content: Text(
                                'Katalog sedang dimuat ulang. '
                                'Ketuk Tambah layanan lagi sebentar.',
                              ),
                            ),
                          );
                          return;
                        }
                        _addService(partnerId, list, owned);
                      },
                    ),
                  );
                },
              ),
            ),
          ],
        );
      },
    );
  }
}
