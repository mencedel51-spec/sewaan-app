// SEWAAN — Laundry Antar Jemput v1 (0049, SOP Riki 12 Des 2026).
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../../core/errors.dart';
import '../../core/money.dart';
import '../../core/result.dart';
import '../../core/supabase_client.dart';
import '../../data/repositories/kontrakan_repository.dart';
import '../../data/repositories/service_repository.dart';
import '../../widgets/partner_avatar.dart';

const laundryStatuses = <String, String>{
  'menunggu_kurir': 'Menunggu kurir jemput',
  'dijemput': 'Dijemput',
  'ditimbang': 'Ditimbang',
  'dicuci': 'Dicuci',
  'disetrika': 'Disetrika',
  'siap_diantar': 'Siap diantar kembali',
  'diantar_kembali': 'Diantar kembali',
  'selesai': 'Selesai',
  'batal': 'Batal',
};

class LaundryRepository {
  final _client = SewaanSupabase.client;

  Future<Result<List<Map<String, dynamic>>>> orders() async {
    try {
      final rows = await _client
          .from('laundry_orders')
          .select()
          .order('created_at', ascending: false)
          .limit(100);
      return Result.ok(
        (rows as List).cast<Map<String, dynamic>>(),
      );
    } catch (e) {
      return Result.fail(SewaanErrorMessages.from(e));
    }
  }

  Future<Result<void>> create({
    required String laundryPartnerId,
    required double estimatedWeightKg,
    required String perfume,
    required String pickupSlot,
    required String address,
    required int pricePerKg,
  }) async {
    final uid = SewaanSupabase.userId;
    if (uid == null) return Result.fail('Silakan login dulu.');
    try {
      await _client.from('laundry_orders').insert({
        'order_code': 'LDY-TEMP',
        'customer_id': uid,
        'laundry_partner_id': laundryPartnerId,
        'estimated_weight_kg': estimatedWeightKg,
        'perfume': perfume,
        'pickup_slot': pickupSlot,
        'pickup_date': _pickupDate(pickupSlot),
        'address_snapshot': address,
        'price_per_kg': pricePerKg,
        'courier_fee': 0,
      });
      return Result.ok(null);
    } catch (e) {
      return Result.fail(SewaanErrorMessages.from(e));
    }
  }

  String _pickupDate(String slot) {
    final now = DateTime.now();
    const startHour = {'pagi': 7, 'siang': 10, 'sore': 13, 'petang': 16};
    var date = DateTime(now.year, now.month, now.day);
    if (slot == 'pagi' || now.hour >= (startHour[slot] ?? 7)) {
      date = date.add(const Duration(days: 1));
    }
    return date.toIso8601String().substring(0, 10);
  }

  Future<Result<void>> transition(
    String orderId,
    String action, {
    String? photoUrl,
    double? actualWeightKg,
    String? note,
  }) async {
    try {
      await _client.rpc(
        'laundry_transition',
        params: {
          'p_order_id': orderId,
          'p_action': action,
          'p_photo_url': photoUrl,
          'p_actual_weight_kg': actualWeightKg,
          'p_note': note,
        },
      );
      return Result.ok(null);
    } catch (e) {
      return Result.fail(SewaanErrorMessages.from(e));
    }
  }

  Future<String?> pickAndUploadPhoto(BuildContext context) async {
    final picked = await ImagePicker().pickImage(
      source: ImageSource.camera,
      maxWidth: 1280,
      imageQuality: 85,
    );
    if (picked == null) return null;
    final result = await KontrakanRepository().uploadPhoto(picked);
    if (result is Fail<String> && context.mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(result.message)));
    }
    return result.value;
  }
}

class LaundryOrderCard extends StatelessWidget {
  const LaundryOrderCard({
    required this.order,
    required this.actions,
    super.key,
  });

  final Map<String, dynamic> order;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    final status = order['status'] as String? ?? '';
    final amount = order['laundry_amount'] as num?;
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Label ${order['order_code']}',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
                Chip(label: Text(laundryStatuses[status] ?? status)),
              ],
            ),
            Text(
              'Jemput ${order['pickup_slot']} • parfum ${order['perfume']} '
              '• perkiraan ${order['estimated_weight_kg']} kg'
              '${order['actual_weight_kg'] == null ? '' : ' • asli ${order['actual_weight_kg']} kg'}',
            ),
            Text('Alamat: ${order['address_snapshot']}'),
            Text(
              'Ongkos antar jemput ${formatRupiah((order['courier_fee'] as num?)?.toInt() ?? 0)} '
              '(dibayar di muka) • laundry '
              '${amount == null ? 'dihitung setelah ditimbang' : formatRupiah(amount.toInt())}',
            ),
            const Text(
              'Garansi 7 hari — kerjaan kurang beres? Diperbaiki gratis.',
            ),
            for (final key in [
              'pickup_photo_url',
              'scale_photo_url',
              'clothes_photo_url',
              'clean_photo_url',
              'handover_photo_url',
            ])
              if ((order[key] as String?)?.isNotEmpty ?? false)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(12),
                    child: Image.network(
                      order[key] as String,
                      height: 160,
                      width: double.infinity,
                      fit: BoxFit.cover,
                    ),
                  ),
                ),
            if (actions.isNotEmpty) ...[
              const SizedBox(height: 8),
              Wrap(spacing: 8, runSpacing: 8, children: actions),
            ],
          ],
        ),
      ),
    );
  }
}

/// Pelanggan: pilih mitra laundry + pesan + pesanan saya.
class CustomerLaundryPage extends StatefulWidget {
  const CustomerLaundryPage({super.key});

  @override
  State<CustomerLaundryPage> createState() => _CustomerLaundryPageState();
}

class _CustomerLaundryPageState extends State<CustomerLaundryPage> {
  final _repo = LaundryRepository();
  final _weight = TextEditingController(text: '3');
  final _address = TextEditingController();
  String _perfume = 'Original';
  String _slot = 'pagi';
  String? _partnerId;
  int _pricePerKg = 10000;
  late Future<Result<List<Map<String, dynamic>>>> _orders;

  @override
  void initState() {
    super.initState();
    _orders = _repo.orders();
  }

  void _reload() => setState(() => _orders = _repo.orders());

  Future<void> _create() async {
    final weight = double.tryParse(_weight.text.replaceAll(',', '.'));
    if (_partnerId == null || weight == null || weight < 2) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Pilih mitra laundry dan berat minimum 2 kg.'),
        ),
      );
      return;
    }
    if (_address.text.trim().length < 10) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Tulis alamat lengkap.')),
      );
      return;
    }
    final result = await _repo.create(
      laundryPartnerId: _partnerId!,
      estimatedWeightKg: weight,
      perfume: _perfume,
      pickupSlot: _slot,
      address: _address.text.trim(),
      pricePerKg: _pricePerKg,
    );
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          result is Fail<void>
              ? result.message
              : 'Pesanan laundry dibuat. Siapkan pakaian dalam kantong berlabel.',
        ),
      ),
    );
    if (result is Ok<void>) _reload();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Laundry Antar Jemput')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          const Text(
            'Antar jemput, timbangan transparan berfoto, label anti '
            'tertukar, garansi 7 hari. Ongkos antar jemput dibayar '
            'di muka; upah laundry setelah pakaian kembali bersih '
            'dan Anda konfirmasi.',
          ),
          const SizedBox(height: 8),
          const Card(
            color: Color(0xFFE8F5EE),
            child: Padding(
              padding: EdgeInsets.all(12),
              child: Text(
                'Siapkan pakaian dalam kantong Anda sendiri. Kurir '
                'membawa label dan spidol, menulis nama Anda + nomor '
                'pesanan, lalu menempelnya di kantong di depan Anda '
                'saat penjemputan dan memfotonya bersama timbangan. '
                'Label yang sama dijaga selama pencucian sampai '
                'pakaian dikemas kembali.',
                style: TextStyle(color: Color(0xFF172A35)),
              ),
            ),
          ),
          const SizedBox(height: 12),
          FutureBuilder(
            future: ServiceRepository().partnerServicesForService(
              'laundry',
            ),
            builder: (context, snapshot) => const SizedBox.shrink(),
          ),
          _LaundryPartnerPicker(
            onSelected: (partnerId, price) => setState(() {
              _partnerId = partnerId;
              _pricePerKg = price;
            }),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _weight,
            keyboardType: const TextInputType.numberWithOptions(
              decimal: true,
            ),
            decoration: const InputDecoration(
              labelText: 'Perkiraan berat (kg, minimum 2)',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 12),
          DropdownButtonFormField<String>(
            initialValue: _perfume,
            decoration: const InputDecoration(
              labelText: 'Parfum',
              border: OutlineInputBorder(),
            ),
            items: const [
              DropdownMenuItem(value: 'Original', child: Text('Original')),
              DropdownMenuItem(value: 'Lavender', child: Text('Lavender')),
              DropdownMenuItem(value: 'Ocean', child: Text('Ocean')),
              DropdownMenuItem(
                value: 'Tanpa parfum',
                child: Text('Tanpa parfum'),
              ),
            ],
            onChanged: (v) => setState(() => _perfume = v ?? 'Original'),
          ),
          const SizedBox(height: 12),
          const Text(
            'Slot penjemputan (WIB): Pagi 07.00-09.00, Siang '
            '10.00-12.00, Sore 13.00-15.00, Petang 16.00-18.00. '
            'Slot pagi ditutup malam sebelumnya; slot lain ditutup '
            'sebelum slot dimulai. Siapkan kantong sebelum slot; '
            'kurir menunggu maks 10 menit.',
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            children: [
              for (final slot in const [
                ('pagi', 'Pagi 07.00-09.00'),
                ('siang', 'Siang 10.00-12.00'),
                ('sore', 'Sore 13.00-15.00'),
                ('petang', 'Petang 16.00-18.00'),
              ])
                ChoiceChip(
                  label: Text(slot.$2),
                  selected: _slot == slot.$1,
                  onSelected: (_) => setState(() => _slot = slot.$1),
                ),
            ],
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _address,
            decoration: const InputDecoration(
              labelText: 'Alamat pengerjaan',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 12),
          FilledButton(
            onPressed: _create,
            child: const Text('Pesan Laundry Antar Jemput'),
          ),
          const SizedBox(height: 20),
          Text(
            'Pesanan laundry saya',
            style: Theme.of(context).textTheme.titleLarge,
          ),
          const SizedBox(height: 8),
          FutureBuilder<Result<List<Map<String, dynamic>>>>(
            future: _orders,
            builder: (context, snapshot) {
              final orders = snapshot.data?.value ?? [];
              if (orders.isEmpty) {
                return const Text('Belum ada pesanan laundry.');
              }
              return Column(
                children: [
                  for (final order in orders)
                    LaundryOrderCard(
                      order: order,
                      actions: [
                        if (order['status'] == 'diantar_kembali')
                          FilledButton(
                            onPressed: () async {
                              final r = await _repo.transition(
                                order['id'] as String,
                                'customer_confirm',
                              );
                              if (!context.mounted) return;
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(
                                  content: Text(
                                    r is Fail<void>
                                        ? r.message
                                        : 'Diterima. Terima kasih!',
                                  ),
                                ),
                              );
                              _reload();
                            },
                            child: const Text('Konfirmasi diterima'),
                          ),
                      ],
                    ),
                ],
              );
            },
          ),
        ],
      ),
    );
  }
}

class _LaundryPartnerPicker extends StatefulWidget {
  const _LaundryPartnerPicker({required this.onSelected});

  final void Function(String partnerId, int pricePerKg) onSelected;

  @override
  State<_LaundryPartnerPicker> createState() =>
      _LaundryPartnerPickerState();
}

class _LaundryPartnerPickerState extends State<_LaundryPartnerPicker> {
  late final Future<List<Map<String, dynamic>>> _future = () async {
    final client = SewaanSupabase.client;
    final service = await client
        .from('services')
        .select('id')
        .eq('slug', 'laundry')
        .maybeSingle();
    if (service == null) return <Map<String, dynamic>>[];
    final rows = await client
        .from('partner_services')
        .select('partner_id, price')
        .eq('service_id', service['id'])
        .eq('is_available', true);
    final offers = (rows as List).cast<Map<String, dynamic>>();
    if (offers.isEmpty) return offers;
    final partners = await client
        .from('partner_profiles_public')
        .select('id, display_name, rating_avg, avatar_url')
        .inFilter(
          'id',
          offers.map((o) => o['partner_id'] as String).toList(),
        );
    final byId = {
      for (final p in (partners as List).cast<Map<String, dynamic>>())
        p['id'] as String: p,
    };
    return [
      for (final o in offers)
        {...o, 'partner': byId[o['partner_id']]},
    ];
  }();

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<List<Map<String, dynamic>>>(
      future: _future,
      builder: (context, snapshot) {
        final offers = snapshot.data ?? [];
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const LinearProgressIndicator();
        }
        if (offers.isEmpty) {
          return const Text(
            'Belum ada mitra laundry terverifikasi. Mitra laundry '
            'pertama sedang dicari di Sewan.',
          );
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Pilih mitra laundry',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            for (final offer in offers)
              Card(
                child: ListTile(
                  leading: PartnerAvatar(
                    name:
                        (offer['partner'] as Map?)?['display_name']
                            as String? ??
                        'Mitra',
                    avatarPath:
                        (offer['partner'] as Map?)?['avatar_url']
                            as String?,
                  ),
                  title: Text(
                    (offer['partner'] as Map?)?['display_name']
                            as String? ??
                        'Mitra laundry',
                  ),
                  subtitle: Text(
                    '${formatRupiah((offer['price'] as num).toInt())}/kg',
                  ),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => widget.onSelected(
                    offer['partner_id'] as String,
                    (offer['price'] as num).toInt(),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}

/// Mitra: tugas laundry + kurir.
class PartnerLaundryPage extends StatefulWidget {
  const PartnerLaundryPage({super.key});

  @override
  State<PartnerLaundryPage> createState() => _PartnerLaundryPageState();
}

class _PartnerLaundryPageState extends State<PartnerLaundryPage> {
  final _repo = LaundryRepository();
  late Future<Result<List<Map<String, dynamic>>>> _orders;

  @override
  void initState() {
    super.initState();
    _orders = _repo.orders();
  }

  void _reload() => setState(() => _orders = _repo.orders());

  Future<void> _act(
    Map<String, dynamic> order,
    String action, {
    bool photo = false,
    bool weight = false,
    String? note,
  }) async {
    String? photoUrl;
    if (photo) {
      photoUrl = await _repo.pickAndUploadPhoto(context);
      if (photoUrl == null) return;
    }
    double? actual;
    if (weight && mounted) {
      final controller = TextEditingController();
      actual = await showDialog<double>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: const Text('Berat asli (kg)'),
          content: TextField(
            controller: controller,
            keyboardType: const TextInputType.numberWithOptions(
              decimal: true,
            ),
            decoration: const InputDecoration(
              labelText: 'Sesuai foto timbangan digital',
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: const Text('Batal'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(dialogContext).pop(
                double.tryParse(controller.text.replaceAll(',', '.')),
              ),
              child: const Text('Simpan'),
            ),
          ],
        ),
      );
      if (actual == null) return;
    }
    final result = await _repo.transition(
      order['id'] as String,
      action,
      photoUrl: photoUrl,
      actualWeightKg: actual,
      note: note,
    );
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          result is Fail<void> ? result.message : 'Tercatat.',
        ),
      ),
    );
    _reload();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Laundry Antar Jemput')),
      body: FutureBuilder<Result<List<Map<String, dynamic>>>>(
        future: _orders,
        builder: (context, snapshot) {
          final orders = snapshot.data?.value ?? [];
          return RefreshIndicator(
            onRefresh: () async => _reload(),
            child: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                const Text(
                  'Kurir yang sama jemput + antar balik satu paket. '
                  'Upah cair per tugas selesai. Kantong berlabel '
                  'nama pelanggan + kode pesanan, jangan dibuka '
                  'di perjalanan.',
                ),
                const SizedBox(height: 8),
                const Card(
                  color: Color(0xFFE8F5EE),
                  child: Padding(
                    padding: EdgeInsets.all(12),
                    child: Text(
                      'Aturan label: pelanggan menyiapkan kantong '
                      'sendiri. Kurir membawa label + spidol/stiker, '
                      'menulis nama pelanggan + nomor pesanan, '
                      'menempelnya di kantong di depan pelanggan '
                      'saat penjemputan, lalu memfotonya bersama '
                      'timbangan. Mitra laundry menjaga label selama '
                      'pencucian dan memakai label yang sama saat '
                      'pengemasan kembali.',
                      style: TextStyle(color: Color(0xFF172A35)),
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                if (orders.isEmpty)
                  const Text('Belum ada pesanan laundry.'),
                for (final order in orders)
                  LaundryOrderCard(
                    order: order,
                    actions: [
                      if (order['status'] == 'menunggu_kurir' &&
                          order['courier_partner_id'] == null)
                        FilledButton(
                          onPressed: () => _act(order, 'claim_courier'),
                          child: const Text('Ambil tugas kurir'),
                        ),
                      if (order['status'] == 'menunggu_kurir' &&
                          order['courier_partner_id'] != null)
                        FilledButton(
                          onPressed: () =>
                              _act(order, 'picked_up', photo: true),
                          child: const Text('Foto + tandai dijemput'),
                        ),
                      if (order['status'] == 'dijemput')
                        FilledButton(
                          onPressed: () => _act(
                            order,
                            'weighed',
                            photo: true,
                            weight: true,
                          ),
                          child: const Text('Foto timbangan + berat'),
                        ),
                      if (order['status'] == 'ditimbang')
                        FilledButton(
                          onPressed: () =>
                              _act(order, 'washing', photo: true),
                          child: const Text('Foto pakaian + dicuci'),
                        ),
                      if (order['status'] == 'dicuci')
                        FilledButton(
                          onPressed: () => _act(order, 'ironing'),
                          child: const Text('Disetrika'),
                        ),
                      if (order['status'] == 'disetrika')
                        FilledButton(
                          onPressed: () =>
                              _act(order, 'ready', photo: true),
                          child: const Text(
                            'Foto bersih berlabel + siap antar',
                          ),
                        ),
                      if (order['status'] == 'siap_diantar' &&
                          order['courier_partner_id'] == null)
                        FilledButton(
                          onPressed: () => _act(order, 'claim_return'),
                          child: const Text('Ambil antar balik'),
                        ),
                      if (order['status'] == 'siap_diantar' &&
                          order['courier_partner_id'] != null)
                        FilledButton(
                          onPressed: () =>
                              _act(order, 'returned', photo: true),
                          child: const Text('Foto serah terima bersih'),
                        ),
                      if (order['courier_partner_id'] != null &&
                          order['status'] != 'selesai')
                        OutlinedButton(
                          onPressed: () => _act(
                            order,
                            'reject_return',
                            note: 'darurat: sakit/motor rusak',
                          ),
                          child: const Text('Darurat sakit/motor rusak'),
                        ),
                    ],
                  ),
              ],
            ),
          );
        },
      ),
    );
  }
}

/// Admin: pantau + tandai cair.
class AdminLaundryPage extends StatefulWidget {
  const AdminLaundryPage({super.key});

  @override
  State<AdminLaundryPage> createState() => _AdminLaundryPageState();
}

class _AdminLaundryPageState extends State<AdminLaundryPage> {
  final _repo = LaundryRepository();
  late Future<Result<List<Map<String, dynamic>>>> _orders;

  @override
  void initState() {
    super.initState();
    _orders = _repo.orders();
  }

  void _reload() => setState(() => _orders = _repo.orders());

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Laundry Antar Jemput')),
      body: FutureBuilder<Result<List<Map<String, dynamic>>>>(
        future: _orders,
        builder: (context, snapshot) {
          final orders = snapshot.data?.value ?? [];
          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              if (orders.isEmpty) const Text('Belum ada pesanan laundry.'),
              for (final order in orders)
                LaundryOrderCard(
                  order: order,
                  actions: [
                    if (order['courier_pickup_done_at'] != null &&
                        order['courier_pickup_paid_at'] == null)
                      FilledButton(
                        onPressed: () async {
                          await _repo.transition(
                            order['id'] as String,
                            'admin_pay_courier_pickup',
                          );
                          _reload();
                        },
                        child: const Text('Cairkan upah jemput'),
                      ),
                    if (order['courier_return_done_at'] != null &&
                        order['courier_return_paid_at'] == null)
                      FilledButton(
                        onPressed: () async {
                          await _repo.transition(
                            order['id'] as String,
                            'admin_pay_courier_return',
                          );
                          _reload();
                        },
                        child: const Text('Cairkan upah antar balik'),
                      ),
                    if (order['customer_confirmed_at'] != null &&
                        order['laundry_paid_at'] == null)
                      FilledButton(
                        onPressed: () async {
                          await _repo.transition(
                            order['id'] as String,
                            'admin_pay_laundry',
                          );
                          _reload();
                        },
                        child: const Text('Cairkan upah laundry'),
                      ),
                  ],
                ),
            ],
          );
        },
      ),
    );
  }
}
