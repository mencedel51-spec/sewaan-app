// SEWAAN — Admin Kontrakan (Phase 16).
//
// Admin menangani escrow kontrakan:
// - menunggu_konfirmasi → konfirmasi pembayaran (survei → menunggu_survei,
//   langsung → deal).
// - survei_tidak_cocok → tandai refund PENUH selesai.
// - deal → tandai dana diteruskan ke pemilik (manual oleh admin/Riki,
//   dipotong biaya layanan; catat bukti transfer di catatan).
// Semua perubahan status lewat RPC kontrakan_transition() (tidak ada
// update langsung). Halaman ini juga menampilkan daftar listing untuk
// pengawasan.
import 'package:flutter/material.dart';

import '../../core/money.dart';
import '../../data/models/kontrakan_listing.dart';
import '../../data/models/kontrakan_order.dart';
import '../../data/repositories/kontrakan_repository.dart';
import '../../widgets/loading.dart';
import '../kontrakan/kontrakan_status.dart';

class AdminKontrakanPage extends StatefulWidget {
  const AdminKontrakanPage({super.key});

  @override
  State<AdminKontrakanPage> createState() => _AdminKontrakanPageState();
}

class _AdminKontrakanPageState extends State<AdminKontrakanPage> {
  final _repo = KontrakanRepository();
  late Future<_Loaded> _future;
  String? _busyId;
  String? _error;

  @override
  void initState() {
    super.initState();
    _future = _load();
  }

  Future<_Loaded> _load() async {
    final orders = await _repo.allOrders();
    if (orders.isFail) throw Exception(orders.message);
    final listings = await _repo.allListings();
    if (listings.isFail) throw Exception(listings.message);
    final list = listings.value ?? const <KontrakanListing>[];
    final orderList = orders.value ?? const <KontrakanOrder>[];
    final ownerIds = list.map((l) => l.ownerId).toSet().toList();
    final renterIds = orderList.map((o) => o.renterId).toSet().toList();
    final ownerNames = await _repo.partnerNames(ownerIds);
    final renterNames = await _repo.renterNames(renterIds);
    return _Loaded(
      orders: orderList,
      listings: list,
      ownerNames: ownerNames.isOk ? ownerNames.value ?? {} : {},
      renterNames: renterNames.isOk ? renterNames.value ?? {} : {},
    );
  }

  Future<void> _reload() async {
    setState(() => _future = _load());
  }

  Future<void> _transition(
    KontrakanOrder order,
    String toStatus,
  ) async {
    String? note;
    if (toStatus == 'dana_diteruskan') {
      note = await showDialog<String>(
        context: context,
        builder: (context) {
          final controller = TextEditingController();
          return AlertDialog(
            title: const Text('Dana diteruskan ke pemilik'),
            content: TextField(
              controller: controller,
              decoration: const InputDecoration(
                labelText: 'Catatan / bukti transfer (opsional)',
                hintText: 'Transfer BCA 12 Des, Rp720.000 ke ...',
                border: OutlineInputBorder(),
              ),
              maxLines: 2,
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(context).pop(),
                child: const Text('Batal'),
              ),
              FilledButton(
                onPressed: () =>
                    Navigator.of(context).pop(controller.text.trim()),
                child: const Text('Tandai diteruskan'),
              ),
            ],
          );
        },
      );
      if (note == null) return;
    }
    setState(() {
      _busyId = order.id;
      _error = null;
    });
    final result = await _repo.transition(
      orderId: order.id,
      toStatus: toStatus,
      note: note?.isEmpty == true ? null : note,
    );
    if (!mounted) return;
    setState(() => _busyId = null);
    if (result.isFail) {
      setState(() => _error = result.message);
      return;
    }
    _reload();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Kontrakan (Admin)')),
      body: FutureBuilder<_Loaded>(
        future: _future,
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const SewaanLoading(message: 'Memuat kontrakan...');
          }
          if (snapshot.hasError) {
            return SewaanErrorView(
              message: snapshot.error.toString(),
              onRetry: _reload,
            );
          }
          final loaded = snapshot.data;
          if (loaded == null) {
            return const SewaanEmptyState(
              icon: Icons.home,
              title: 'Belum ada data kontrakan',
              subtitle: 'Listing dan pesanan kontrakan akan tampil di sini.',
            );
          }
          final listingById = {
            for (final l in loaded.listings) l.id: l,
          };
          return RefreshIndicator(
            onRefresh: _reload,
            child: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                Text(
                  'Pesanan (${loaded.orders.length})',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                const SizedBox(height: 8),
                if (loaded.orders.isEmpty)
                  const Card(
                    child: Padding(
                      padding: EdgeInsets.all(16),
                      child: Text('Belum ada pesanan kontrakan.'),
                    ),
                  ),
                for (final order in loaded.orders) ...[
                  _orderCard(context, order, loaded, listingById),
                  const SizedBox(height: 8),
                ],
                const SizedBox(height: 16),
                Text(
                  'Listing (${loaded.listings.length})',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                const SizedBox(height: 8),
                if (loaded.listings.isEmpty)
                  const Card(
                    child: Padding(
                      padding: EdgeInsets.all(16),
                      child: Text('Belum ada listing kontrakan.'),
                    ),
                  ),
                for (final listing in loaded.listings)
                  Card(
                    child: ListTile(
                      leading: const Icon(Icons.home),
                      title: Text(listing.title),
                      subtitle: Text(
                        '${formatRupiah(listing.price)} '
                        '${listing.pricePeriodLabel} • '
                        '${listing.isActive ? "Aktif" : "Nonaktif"} • '
                        '${listing.surveyReady ? "Siap disurvei" : "Tanpa survei"} • '
                        'Pemilik: ${loaded.ownerNames[listing.ownerId] ?? "—"}',
                      ),
                    ),
                  ),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _orderCard(
    BuildContext context,
    KontrakanOrder order,
    _Loaded loaded,
    Map<String, KontrakanListing> listingById,
  ) {
    final listing = listingById[order.listingId];
    final actions = kontrakanAdminActions(order.status, order.flow);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              order.orderCode,
              style: Theme.of(context).textTheme.titleMedium,
            ),
            Text('Kontrakan: ${listing?.title ?? order.listingId}'),
            Text(
              'Penyewa: ${loaded.renterNames[order.renterId] ?? "—"} • '
              'Pemilik: ${loaded.ownerNames[listing?.ownerId ?? ""] ?? "—"}',
            ),
            Text(
              'Sewa ${formatRupiah(order.rentAmount)} • '
              'Fee ${formatRupiah(order.serviceFee)} • '
              'Pemilik terima ${formatRupiah(order.ownerAmount)}',
            ),
            Text(
              '${kontrakanFlowLabel(order.flow)} • '
              '${kontrakanStatusLabel(order.status)}',
              style: TextStyle(
                color: Theme.of(context).colorScheme.primary,
                fontWeight: FontWeight.w600,
              ),
            ),
            if (order.payoutNote != null && order.payoutNote!.isNotEmpty)
              Text('Catatan dana: ${order.payoutNote}'),
            if (order.status == 'menunggu_konfirmasi')
              const Text(
                'Penyewa mengaku sudah transfer. Periksa rekening SEWAAN '
                'sebelum mengonfirmasi.',
              ),
            if (order.status == 'survei_tidak_cocok')
              const Text(
                'Survei tidak cocok — refund PENUH ke penyewa, tanpa '
                'potongan. Pemilik tidak dipotong biaya.',
              ),
            if (order.status == 'deal')
              const Text(
                'Deal disepakati. Teruskan dana ke pemilik secara manual '
                'dipotong biaya layanan, lalu tandai di sini.',
              ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              children: [
                if (actions.contains('konfirmasi_survei'))
                  FilledButton(
                    onPressed: _busyId == order.id
                        ? null
                        : () => _transition(order, 'menunggu_survei'),
                    child: const Text('Konfirmasi bayar — lanjut survei'),
                  ),
                if (actions.contains('konfirmasi_deal'))
                  FilledButton(
                    onPressed: _busyId == order.id
                        ? null
                        : () => _transition(order, 'deal'),
                    child: const Text('Konfirmasi bayar — deal'),
                  ),
                if (actions.contains('refund'))
                  FilledButton(
                    onPressed: _busyId == order.id
                        ? null
                        : () => _transition(order, 'refund'),
                    child: const Text('Tandai refund selesai'),
                  ),
                if (actions.contains('dana_diteruskan'))
                  FilledButton(
                    onPressed: _busyId == order.id
                        ? null
                        : () => _transition(order, 'dana_diteruskan'),
                    child: const Text('Tandai dana diteruskan'),
                  ),
              ],
            ),
            if (_error != null && _busyId == null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  _error!,
                  style: const TextStyle(color: Colors.red),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _Loaded {
  const _Loaded({
    required this.orders,
    required this.listings,
    required this.ownerNames,
    required this.renterNames,
  });
  final List<KontrakanOrder> orders;
  final List<KontrakanListing> listings;
  final Map<String, String> ownerNames;
  final Map<String, String> renterNames;
}
