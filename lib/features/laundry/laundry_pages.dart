// SEWAAN — Laundry Antar Jemput v1 (0049, SOP Riki 12 Des 2026).
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../../core/errors.dart';
import '../../core/money.dart';
import '../../core/result.dart';
import '../../core/supabase_client.dart';
import '../../data/repositories/kontrakan_repository.dart';
import '../../widgets/partner_avatar.dart';
import '../partner/accept_gate_check.dart';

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

const laundrySlotLabels = <String, String>{
  'pagi': 'Pagi 07.00-09.00',
  'siang': 'Siang 10.00-12.00',
  'sore': 'Sore 13.00-15.00',
  'petang': 'Petang 16.00-18.00',
};

String formatTanggalIndonesia(DateTime date) {
  const bulan = [
    'Januari', 'Februari', 'Maret', 'April', 'Mei', 'Juni', 'Juli',
    'Agustus', 'September', 'Oktober', 'November', 'Desember',
  ];
  const hari = [
    'Senin', 'Selasa', 'Rabu', 'Kamis', 'Jumat', 'Sabtu', 'Minggu',
  ];
  return '${hari[date.weekday - 1]}, ${date.day} '
      '${bulan[date.month - 1]} ${date.year}';
}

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

  /// Pesanan milik pelanggan yang masuk saja.
  Future<Result<List<Map<String, dynamic>>>> myOrders() async {
    final uid = SewaanSupabase.userId;
    if (uid == null) return Result.fail('Silakan login dulu.');
    try {
      final rows = await _client
          .from('laundry_orders')
          .select()
          .eq('customer_id', uid)
          .order('created_at', ascending: false)
          .limit(100);
      return Result.ok((rows as List).cast<Map<String, dynamic>>());
    } catch (e) {
      return Result.fail(SewaanErrorMessages.from(e));
    }
  }

  /// Id partner_profiles mitra yang masuk (null bila bukan mitra).
  Future<Result<String?>> myPartnerId() async {
    final uid = SewaanSupabase.userId;
    if (uid == null) return Result.fail('Silakan login dulu.');
    try {
      final row = await _client
          .from('partner_profiles')
          .select('id')
          .eq('user_id', uid)
          .maybeSingle();
      return Result.ok(row?['id'] as String?);
    } catch (e) {
      return Result.fail(SewaanErrorMessages.from(e));
    }
  }

  /// Pesanan yang memang tugas mitra ini (mitra laundry terpilih
  /// atau kurir yang ditugaskan) plus pesanan menunggu kurir /
  /// siap diantar tanpa kurir yang boleh diambil kurir.
  Future<Result<List<Map<String, dynamic>>>> ordersForPartner(
    String partnerId,
  ) async {
    try {
      final rows = await _client
          .from('laundry_orders')
          .select()
          .or(
            'laundry_partner_id.eq.$partnerId,'
            'courier_partner_id.eq.$partnerId,'
            'and(status.eq.menunggu_kurir,courier_partner_id.is.null),'
            'and(status.eq.siap_diantar,courier_partner_id.is.null)',
          )
          .order('created_at', ascending: false)
          .limit(100);
      return Result.ok((rows as List).cast<Map<String, dynamic>>());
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
    String? landmark,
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
        if (landmark != null && landmark.trim().isNotEmpty)
          'landmark': landmark.trim(),
        'price_per_kg': pricePerKg,
        'courier_fee': 0,
      });
      return Result.ok(null);
    } catch (e) {
      return Result.fail(SewaanErrorMessages.from(e));
    }
  }

  /// Tanggal jemput hasil hitungan slot (ditampilkan ke pelanggan
  /// sebelum pesan supaya tidak menunggu di hari yang salah).
  static DateTime pickupDateFor(String slot, [DateTime? at]) {
    final now = at ?? DateTime.now();
    const startHour = {'pagi': 7, 'siang': 10, 'sore': 13, 'petang': 16};
    var date = DateTime(now.year, now.month, now.day);
    if (slot == 'pagi' || now.hour >= (startHour[slot] ?? 7)) {
      date = date.add(const Duration(days: 1));
    }
    return date;
  }

  String _pickupDate(String slot) =>
      pickupDateFor(slot).toIso8601String().substring(0, 10);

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
                Chip(
                    label: Text(
                      laundryStatuses[status] ?? 'Status tidak dikenal',
                    ),
                  ),
              ],
            ),
            Text(
              'Jemput ${_pickupLabel(order)} • parfum ${order['perfume']} '
              '• perkiraan ${order['estimated_weight_kg']} kg'
              '${order['actual_weight_kg'] == null ? '' : ' • asli ${order['actual_weight_kg']} kg'}',
            ),
            Text('Alamat penjemputan: ${order['address_snapshot']}'),
            if (((order['landmark'] as String?) ?? '').trim().isNotEmpty)
              Text('Patokan: ${(order['landmark'] as String).trim()}'),
            Text(
              _courierFeeLabel(order),
            ),
            Text(
              'Biaya laundry: '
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
                      errorBuilder: (_, _, _) => const SizedBox(
                        height: 160,
                        child: Center(
                          child: Text(
                            'Foto tidak bisa dimuat. Cek koneksi lalu '
                            'muat ulang.',
                          ),
                        ),
                      ),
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

String _pickupLabel(Map<String, dynamic> order) {
  final slot = laundrySlotLabels[order['pickup_slot']] ??
      '${order['pickup_slot'] ?? '-'}';
  final date = DateTime.tryParse('${order['pickup_date'] ?? ''}');
  if (date == null) return slot;
  return '${formatTanggalIndonesia(date)} • $slot';
}

String _courierFeeLabel(Map<String, dynamic> order) {
  final fee = (order['courier_fee'] as num?)?.toInt() ?? 0;
  if (fee <= 0) {
    return 'Ongkos antar jemput: belum ada ongkos tercatat untuk '
        'pesanan ini.';
  }
  return 'Ongkos antar jemput ${formatRupiah(fee)} dibayar tunai '
      'saat penjemputan bila ada.';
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
  final _landmark = TextEditingController();
  bool _busy = false;
  String? _confirmBusyId;
  String _perfume = 'Original';
  String _slot = 'pagi';
  String? _partnerId;
  int _pricePerKg = 10000;
  late Future<Result<List<Map<String, dynamic>>>> _orders;

  @override
  void initState() {
    super.initState();
    _orders = _repo.myOrders();
  }

  @override
  void dispose() {
    _weight.dispose();
    _address.dispose();
    _landmark.dispose();
    super.dispose();
  }

  void _reload() {
    if (mounted) setState(() => _orders = _repo.myOrders());
  }

  Future<void> _create() async {
    if (_busy) return;
    final weight = double.tryParse(_weight.text.replaceAll(',', '.'));
    if (_partnerId == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Pilih mitra laundry dulu.')),
      );
      return;
    }
    if (weight == null || !weight.isFinite || weight < 2 || weight > 100) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Berat perkiraan harus angka antara 2 sampai 100 kg.',
          ),
        ),
      );
      return;
    }
    if (_address.text.trim().length < 10) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Tulis alamat penjemputan lengkap.')),
      );
      return;
    }
    // Gerbang nomor HP sebelum pesan (build 68).
    if (!await ensureCustomerPhone(context)) return;
    if (!mounted) return;
    setState(() => _busy = true);
    final result = await _repo.create(
      laundryPartnerId: _partnerId!,
      estimatedWeightKg: weight,
      perfume: _perfume,
      pickupSlot: _slot,
      address: _address.text.trim(),
      pricePerKg: _pricePerKg,
      landmark: _landmark.text,
    );
    if (!mounted) return;
    setState(() => _busy = false);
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

  Future<void> _confirmReceived(Map<String, dynamic> order) async {
    if (_confirmBusyId != null) return;
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Konfirmasi pakaian diterima?'),
        content: const Text(
          'Pastikan pakaian bersih sudah Anda terima. Konfirmasi ini '
          'menyelesaikan pesanan dan tidak bisa dibatalkan.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Belum'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Ya, sudah diterima'),
          ),
        ],
      ),
    );
    if (confirm != true || !mounted) return;
    setState(() => _confirmBusyId = order['id'] as String);
    final r = await _repo.transition(
      order['id'] as String,
      'customer_confirm',
    );
    if (!mounted) return;
    setState(() => _confirmBusyId = null);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          r is Fail<void> ? r.message : 'Diterima. Terima kasih!',
        ),
      ),
    );
    if (r is Ok<void>) _reload();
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
            'tunai saat penjemputan bila ada; biaya laundry setelah '
            'pakaian kembali bersih dan Anda konfirmasi.',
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
          _LaundryPartnerPicker(
            selectedPartnerId: _partnerId,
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
          Text(
            'Penjemputan: '
            '${formatTanggalIndonesia(LaundryRepository.pickupDateFor(_slot))}'
            ' • ${laundrySlotLabels[_slot]} WIB',
            style: const TextStyle(fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _address,
            decoration: const InputDecoration(
              labelText: 'Alamat penjemputan',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _landmark,
            decoration: const InputDecoration(
              labelText: 'Patokan (mis. dekat masjid / warung)',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 12),
          FilledButton(
            onPressed: _busy ? null : _create,
            child: Text(
              _busy ? 'Membuat pesanan...' : 'Pesan Laundry Antar Jemput',
            ),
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
              if (snapshot.connectionState == ConnectionState.waiting) {
                return const Padding(
                  padding: EdgeInsets.all(16),
                  child: Center(child: CircularProgressIndicator()),
                );
              }
              final result = snapshot.data;
              if (result is Fail<List<Map<String, dynamic>>>) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Pesanan belum bisa dimuat. ${result.message}'),
                    const SizedBox(height: 8),
                    OutlinedButton(
                      onPressed: _reload,
                      child: const Text('Coba lagi'),
                    ),
                  ],
                );
              }
              final orders = result?.value ?? [];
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
                            onPressed: _confirmBusyId == null
                                ? () => _confirmReceived(order)
                                : null,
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
  const _LaundryPartnerPicker({
    required this.onSelected,
    this.selectedPartnerId,
  });

  final void Function(String partnerId, int pricePerKg) onSelected;
  final String? selectedPartnerId;

  @override
  State<_LaundryPartnerPicker> createState() =>
      _LaundryPartnerPickerState();
}

class _LaundryPartnerPickerState extends State<_LaundryPartnerPicker> {
  late Future<List<Map<String, dynamic>>> _future = _load();

  Future<List<Map<String, dynamic>>> _load() async {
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
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<List<Map<String, dynamic>>>(
      future: _future,
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const LinearProgressIndicator();
        }
        if (snapshot.hasError) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Daftar mitra laundry belum bisa dimuat. '
                '${SewaanErrorMessages.from(snapshot.error)}',
              ),
              const SizedBox(height: 8),
              OutlinedButton(
                onPressed: () => setState(() => _future = _load()),
                child: const Text('Coba lagi'),
              ),
            ],
          );
        }
        final offers = snapshot.data ?? [];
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
                  selected:
                      offer['partner_id'] == widget.selectedPartnerId,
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
                    offer['partner_id'] == widget.selectedPartnerId
                        ? 'Terpilih • '
                              '${formatRupiah((offer['price'] as num).toInt())}/kg'
                        : '${formatRupiah((offer['price'] as num).toInt())}/kg',
                  ),
                  trailing: Icon(
                    offer['partner_id'] == widget.selectedPartnerId
                        ? Icons.check_circle
                        : Icons.radio_button_unchecked,
                  ),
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

/// Mitra: tugas laundry + kurir. Hanya pesanan yang memang tugas
/// mitra ini yang tampil dengan tombol aksi (build 68), plus
/// pesanan menunggu kurir / siap diantar tanpa kurir yang boleh
/// diambil.
class PartnerLaundryPage extends StatefulWidget {
  const PartnerLaundryPage({super.key});

  @override
  State<PartnerLaundryPage> createState() => _PartnerLaundryPageState();
}

class _PartnerLaundryPageState extends State<PartnerLaundryPage> {
  final _repo = LaundryRepository();
  late Future<Result<List<Map<String, dynamic>>>> _orders;
  String? _partnerId;
  String? _busyOrderId;

  @override
  void initState() {
    super.initState();
    _orders = _load();
  }

  Future<Result<List<Map<String, dynamic>>>> _load() async {
    final me = await _repo.myPartnerId();
    if (me is Fail<String?>) return Result.fail(me.message);
    final partnerId = me.value;
    if (partnerId == null) {
      return Result.fail(
        'Anda belum terdaftar sebagai mitra. Daftar dulu di '
        'Beranda Mitra.',
      );
    }
    _partnerId = partnerId;
    return _repo.ordersForPartner(partnerId);
  }

  Future<void> _reload() async {
    final future = _load();
    if (mounted) setState(() => _orders = future);
    await future;
  }

  /// Dialog berat asli dengan validasi SEBELUM unggah foto:
  /// angka valid, 0 < kg <= 100. Teks tak valid diberi pesan,
  /// dialog tidak tertutup diam-diam.
  Future<double?> _askWeight() async {
    final controller = TextEditingController();
    String? errorText;
    final value = await showDialog<double>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, setDialogState) => AlertDialog(
          title: const Text('Berat asli (kg)'),
          content: TextField(
            controller: controller,
            keyboardType: const TextInputType.numberWithOptions(
              decimal: true,
            ),
            decoration: InputDecoration(
              labelText: 'Sesuai foto timbangan digital',
              errorText: errorText,
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: const Text('Batal'),
            ),
            FilledButton(
              onPressed: () {
                final parsed = double.tryParse(
                  controller.text.trim().replaceAll(',', '.'),
                );
                if (parsed == null ||
                    !parsed.isFinite ||
                    parsed <= 0 ||
                    parsed > 100) {
                  setDialogState(() {
                    errorText =
                        'Tulis berat yang benar, lebih dari 0 sampai '
                        '100 kg. Contoh: 3,5';
                  });
                  return;
                }
                Navigator.of(dialogContext).pop(parsed);
              },
              child: const Text('Simpan'),
            ),
          ],
        ),
      ),
    );
    controller.dispose();
    return value;
  }

  /// Alasan darurat dipilih/diketik mitra sendiri (bukan hardcode),
  /// dengan konfirmasi sebelum tercatat.
  Future<String?> _askEmergencyReason() async {
    const reasons = [
      'Sakit',
      'Motor rusak',
      'Kecelakaan',
      'Keluarga darurat',
      'Lainnya',
    ];
    var selected = reasons.first;
    final controller = TextEditingController();
    String? errorText;
    final value = await showDialog<String>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, setDialogState) => AlertDialog(
          title: const Text('Darurat — tidak bisa antar balik'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Pilih alasan sebenarnya. Tugas antar balik akan '
                  'ditawarkan ke kurir lain.',
                ),
                const SizedBox(height: 8),
                RadioGroup<String>(
                  groupValue: selected,
                  onChanged: (v) =>
                      setDialogState(() => selected = v ?? selected),
                  child: Column(
                    children: [
                      for (final reason in reasons)
                        RadioListTile<String>(
                          contentPadding: EdgeInsets.zero,
                          title: Text(reason),
                          value: reason,
                        ),
                    ],
                  ),
                ),
                TextField(
                  controller: controller,
                  decoration: InputDecoration(
                    labelText: selected == 'Lainnya'
                        ? 'Tulis alasannya (wajib)'
                        : 'Keterangan tambahan (opsional)',
                    errorText: errorText,
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: const Text('Batal'),
            ),
            FilledButton(
              onPressed: () {
                final note = controller.text.trim();
                if (selected == 'Lainnya' && note.isEmpty) {
                  setDialogState(() {
                    errorText = 'Tulis alasan daruratnya.';
                  });
                  return;
                }
                Navigator.of(dialogContext).pop(
                  note.isEmpty ? selected : '$selected — $note',
                );
              },
              child: const Text('Ya, saya darurat'),
            ),
          ],
        ),
      ),
    );
    controller.dispose();
    return value;
  }

  Future<void> _act(
    Map<String, dynamic> order,
    String action, {
    bool photo = false,
    bool weight = false,
    String? note,
  }) async {
    if (_busyOrderId != null) return;
    // Berat divalidasi dulu, baru foto diunggah.
    double? actual;
    if (weight) {
      actual = await _askWeight();
      if (actual == null || !mounted) return;
    }
    String? photoUrl;
    if (photo) {
      photoUrl = await _repo.pickAndUploadPhoto(context);
      if (photoUrl == null || !mounted) return;
    }
    setState(() => _busyOrderId = order['id'] as String);
    final result = await _repo.transition(
      order['id'] as String,
      action,
      photoUrl: photoUrl,
      actualWeightKg: actual,
      note: note,
    );
    if (!mounted) return;
    setState(() => _busyOrderId = null);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(result is Fail<void> ? result.message : 'Tercatat.'),
      ),
    );
    if (result is Ok<void>) await _reload();
  }

  Future<void> _emergency(Map<String, dynamic> order) async {
    final reason = await _askEmergencyReason();
    if (reason == null || !mounted) return;
    await _act(order, 'reject_return', note: 'darurat: $reason');
  }

  List<Widget> _actionsFor(Map<String, dynamic> order) {
    final partnerId = _partnerId;
    if (partnerId == null) return const [];
    final status = order['status'] as String?;
    final isLaundry = order['laundry_partner_id'] == partnerId;
    final isCourier = order['courier_partner_id'] == partnerId;
    final noCourier = order['courier_partner_id'] == null;
    final locked = _busyOrderId != null;
    FilledButton filled(String label, VoidCallback onPressed) =>
        FilledButton(onPressed: locked ? null : onPressed, child: Text(label));
    return [
      if (status == 'menunggu_kurir' && noCourier && !isLaundry)
        filled('Ambil tugas kurir', () => _act(order, 'claim_courier')),
      if (status == 'menunggu_kurir' && isCourier)
        filled(
          'Foto + tandai dijemput',
          () => _act(order, 'picked_up', photo: true),
        ),
      if (status == 'dijemput' && isLaundry)
        filled(
          'Foto timbangan + berat',
          () => _act(order, 'weighed', photo: true, weight: true),
        ),
      if (status == 'ditimbang' && isLaundry)
        filled(
          'Foto pakaian + dicuci',
          () => _act(order, 'washing', photo: true),
        ),
      if (status == 'dicuci' && isLaundry)
        filled('Disetrika', () => _act(order, 'ironing')),
      if (status == 'disetrika' && isLaundry)
        filled(
          'Foto bersih berlabel + siap antar',
          () => _act(order, 'ready', photo: true),
        ),
      if (status == 'siap_diantar' && noCourier && !isLaundry)
        filled('Ambil antar balik', () => _act(order, 'claim_return')),
      if (status == 'siap_diantar' && isCourier)
        filled(
          'Foto serah terima bersih',
          () => _act(order, 'returned', photo: true),
        ),
      if (isCourier &&
          const {
            'dijemput',
            'ditimbang',
            'dicuci',
            'disetrika',
            'siap_diantar',
          }.contains(status))
        OutlinedButton(
          onPressed: locked ? null : () => _emergency(order),
          child: const Text('Darurat — tidak bisa antar balik'),
        ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Laundry Antar Jemput')),
      body: FutureBuilder<Result<List<Map<String, dynamic>>>>(
        future: _orders,
        builder: (context, snapshot) {
          return RefreshIndicator(
            onRefresh: _reload,
            child: ListView(
              padding: const EdgeInsets.all(16),
              physics: const AlwaysScrollableScrollPhysics(),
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
                if (snapshot.connectionState == ConnectionState.waiting)
                  const Padding(
                    padding: EdgeInsets.all(16),
                    child: Center(child: CircularProgressIndicator()),
                  )
                else if (snapshot.data is Fail<List<Map<String, dynamic>>>)
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Pesanan laundry belum bisa dimuat. '
                        '${(snapshot.data as Fail).message}',
                      ),
                      const SizedBox(height: 8),
                      OutlinedButton(
                        onPressed: _reload,
                        child: const Text('Coba lagi'),
                      ),
                    ],
                  )
                else if ((snapshot.data?.value ?? []).isEmpty)
                  const Text(
                    'Belum ada tugas laundry untuk Anda. Tugas yang '
                    'menjadi tanggung jawab Anda akan muncul di sini.',
                  )
                else
                  for (final order in snapshot.data!.value!)
                    LaundryOrderCard(
                      order: order,
                      actions: _actionsFor(order),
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
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Center(child: CircularProgressIndicator());
          }
          final result = snapshot.data;
          if (result is Fail<List<Map<String, dynamic>>>) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      'Pesanan laundry belum bisa dimuat. '
                      '${result.message}',
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 12),
                    FilledButton(
                      onPressed: _reload,
                      child: const Text('Coba lagi'),
                    ),
                  ],
                ),
              ),
            );
          }
          final orders = result?.value ?? [];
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
                          if (mounted) _reload();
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
                          if (mounted) _reload();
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
                          if (mounted) _reload();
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
