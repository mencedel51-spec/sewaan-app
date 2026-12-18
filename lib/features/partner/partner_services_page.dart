// SEWAAN MITRA - Partner services & pricing.
//
// The partner picks services from the shared catalogue (services table)
// and sets their own price per service (partner_services.price). The
// price the partner sets here is the price the consumer app shows for
// that partner. Honest empty states when the catalogue is still empty.

import '../../widgets/panduan_layanan.dart';
import 'package:flutter/material.dart';

import '../../core/errors.dart';
import '../../core/money.dart';
import '../../core/result.dart';
import '../../core/supabase_client.dart';
import '../../data/repositories/partner_repository.dart';

class PartnerServicesPage extends StatefulWidget {
  const PartnerServicesPage({super.key});

  @override
  State<PartnerServicesPage> createState() => _PartnerServicesPageState();
}

/// Harga dari teks warga: menerima format bertitik (50.000),
/// wajib lebih dari 0 dan tidak lebih dari batas wajar.
int? parsePartnerPrice(String text) {
  final digits = text.replaceAll(RegExp(r'[^0-9]'), '');
  if (digits.isEmpty) return null;
  final value = int.tryParse(digits);
  if (value == null || value <= 0 || value > 100000000) return null;
  return value;
}

const partnerPriceError =
    'Tulis harga yang benar, lebih dari Rp0. Contoh: 50.000';

class _PartnerServicesPageState extends State<PartnerServicesPage> {
  final _repo = PartnerRepository();
  final Set<String> _busyServiceIds = {};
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
        .eq('is_active', true)
        .isFilter('deleted_at', null)
        .order('name', ascending: true)
        .limit(200);
    return List<Map<String, dynamic>>.from(rows as List);
  }

  void _reload(String partnerId) {
    setState(() {
      _mine = _repo.myServices(partnerId);
      _catalogue = _loadCatalogue()
          .then<Result<List<Map<String, dynamic>>>>(Ok.new)
          .catchError(
            (e) => Fail<List<Map<String, dynamic>>>(
              SewaanErrorMessages.from(e),
            ),
          );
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
    String? errorText;
    final price = await showDialog<int>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: Text('Harga - $name'),
          content: TextField(
            controller: controller,
            keyboardType: TextInputType.number,
            decoration: InputDecoration(
              labelText: 'Harga (Rp)',
              hintText: 'contoh: 50.000',
              errorText: errorText,
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Batal'),
            ),
            FilledButton(
              onPressed: () {
                final parsed = parsePartnerPrice(controller.text);
                if (parsed == null) {
                  setDialogState(() => errorText = partnerPriceError);
                  return;
                }
                Navigator.pop(context, parsed);
              },
              child: const Text('Simpan'),
            ),
          ],
        ),
      ),
    );
    controller.dispose();
    if (price == null || !mounted) return;
    final r = await _repo.updateService(row['id'] as String, {'price': price});
    if (!mounted) return;
    if (r is Fail<void>) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(r.message)));
    } else {
      _reload(partnerId);
    }
  }

  Future<void> _deleteService(
    String partnerId,
    Map<String, dynamic> row,
  ) async {
    final name = ((row['services'] as Map?)?['name'] as String?) ?? 'Layanan';
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Hapus layanan $name?'),
        content: const Text(
          'Layanan ini tidak akan tampil lagi ke pelanggan. '
          'Anda bisa menambahkannya lagi nanti dari katalog.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Batal'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Ya, hapus'),
          ),
        ],
      ),
    );
    if (confirm != true || !mounted) return;
    setState(() => _busyServiceIds.add(row['id'] as String));
    final r = await _repo.removeService(row['id'] as String);
    if (!mounted) return;
    setState(() => _busyServiceIds.remove(row['id'] as String));
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          r is Fail<String> ? r.message : (r.value ?? 'Selesai.'),
        ),
      ),
    );
    if (r is! Fail<String>) _reload(partnerId);
  }

  Future<void> _addService(
    String partnerId,
    List<Map<String, dynamic>> catalogue,
    Set<String> ownedServiceIds, {
    String? preselectedId,
  }) async {
    String? selectedId = preselectedId;
    final priceController = TextEditingController();
    final available =
        catalogue.where((s) => !ownedServiceIds.contains(s['id'])).toList();
    if (available.isEmpty) {
      priceController.dispose();
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Semua layanan katalog sudah Anda miliki.'),
        ),
      );
      return;
    }
    String? errorText;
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
                decoration: InputDecoration(
                  labelText: 'Harga Anda (Rp)',
                  hintText: 'contoh: 50.000',
                  errorText: errorText,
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
              onPressed: () {
                if (selectedId == null) {
                  setDialogState(
                    () => errorText = 'Pilih layanan dulu.',
                  );
                  return;
                }
                if (parsePartnerPrice(priceController.text) == null) {
                  setDialogState(() => errorText = partnerPriceError);
                  return;
                }
                Navigator.pop(context, true);
              },
              child: const Text('Tambah'),
            ),
          ],
        ),
      ),
    );
    final price = parsePartnerPrice(priceController.text);
    priceController.dispose();
    if (saved != true || selectedId == null || price == null || !mounted) {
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
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(result.message, textAlign: TextAlign.center),
                    const SizedBox(height: 12),
                    FilledButton(
                      onPressed: () =>
                          setState(() => _profile = _repo.myProfile()),
                      child: const Text('Coba lagi'),
                    ),
                  ],
                ),
              ),
            );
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
              .catchError(
            (e) => Fail<List<Map<String, dynamic>>>(
              SewaanErrorMessages.from(e),
            ),
          );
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
          return Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    'Layanan Anda belum bisa dimuat. ${result.message}',
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 12),
                  FilledButton(
                    onPressed: () => _reload(partnerId),
                    child: const Text('Coba lagi'),
                  ),
                ],
              ),
            ),
          );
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
                        return RefreshIndicator(
                          onRefresh: () async => _reload(partnerId),
                          child: ListView(
                            physics: const AlwaysScrollableScrollPhysics(),
                            padding: const EdgeInsets.all(16),
                            children: [
                              const Text(
                                'Anda belum punya layanan. Pilih dari '
                                'katalog ini, lalu atur harga Anda.',
                                textAlign: TextAlign.center,
                              ),
                              const SizedBox(height: 12),
                              if (cat case Fail<List<Map<String, dynamic>>> f)
                                Column(
                                  children: [
                                    Text(
                                      'Katalog belum bisa dimuat. '
                                      '${f.message}',
                                      textAlign: TextAlign.center,
                                    ),
                                    const SizedBox(height: 8),
                                    OutlinedButton(
                                      onPressed: () => _reload(partnerId),
                                      child: const Text('Coba lagi'),
                                    ),
                                  ],
                                )
                              else if (list.isEmpty)
                                const Text(
                                  'Katalog layanan masih kosong.',
                                  textAlign: TextAlign.center,
                                ),
                            for (final svc in list)
                              Card(
                                child: ListTile(
                                  title: Text('${svc['name']}'),
                                  subtitle: Text(
                                      'Patokan ${formatRupiah((svc['base_price'] as num?)?.toInt() ?? 0)}'),
                                  trailing: const Icon(Icons.add),
                                  onTap: () => _addService(
                                    partnerId,
                                    list,
                                    owned,
                                    preselectedId: svc['id'] as String?,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        );
                      },
                    )
                  : RefreshIndicator(
                      onRefresh: () async => _reload(partnerId),
                      child: ListView.builder(
                        physics: const AlwaysScrollableScrollPhysics(),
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
                                  onChanged: _busyServiceIds.contains(
                                        row['id'],
                                      )
                                      ? null
                                      : (v) async {
                                          setState(
                                            () => _busyServiceIds.add(
                                              row['id'] as String,
                                            ),
                                          );
                                          final r = await _repo.updateService(
                                            row['id'] as String,
                                            {'is_available': v},
                                          );
                                          if (!mounted) return;
                                          setState(
                                            () => _busyServiceIds.remove(
                                              row['id'] as String,
                                            ),
                                          );
                                          if (r is Fail<void>) {
                                            ScaffoldMessenger.of(context)
                                                .showSnackBar(
                                              SnackBar(
                                                content: Text(r.message),
                                              ),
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
                                  onPressed: _busyServiceIds.contains(
                                        row['id'],
                                      )
                                      ? null
                                      : () => _editPrice(partnerId, row),
                                ),
                                IconButton(
                                  icon: const Icon(Icons.delete),
                                  tooltip: 'Hapus layanan',
                                  onPressed: _busyServiceIds.contains(
                                        row['id'],
                                      )
                                      ? null
                                      : () =>
                                            _deleteService(partnerId, row),
                                ),
                              ],
                            ),
                          ),
                        );
                        },
                      ),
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
