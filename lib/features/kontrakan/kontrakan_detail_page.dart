// SEWAAN — Detail kontrakan + pilih alur sewa (Phase 16).
//
// Menampilkan foto, deskripsi lengkap, harga, alamat, status siap
// disurvei. Penyewa memilih alur: "Survei dulu" atau "Bayar langsung",
// lalu menekan "Sewa Kontrakan" — order dibuat (status menunggu_bayar)
// dan pelanggan diarahkan ke halaman pembayaran transfer manual.
// TANPA tunai: pembayaran kontrakan hanya transfer manual lewat aplikasi.
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../core/money.dart';
import '../../core/result.dart';
import '../../data/models/kontrakan_listing.dart';
import '../../data/repositories/kontrakan_repository.dart';
import '../../widgets/loading.dart';
import '../../widgets/primary_button.dart';
import 'kontrakan_fee.dart';
import 'kontrakan_status.dart';

class KontrakanDetailPage extends StatefulWidget {
  const KontrakanDetailPage({required this.listingId, super.key});

  final String listingId;

  @override
  State<KontrakanDetailPage> createState() => _KontrakanDetailPageState();
}

class _KontrakanDetailPageState extends State<KontrakanDetailPage> {
  final _repo = KontrakanRepository();
  late Future<Result<KontrakanListing>> _future;
  String _flow = 'survey';
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _future = _repo.getListing(widget.listingId);
  }

  Future<void> _createOrder(KontrakanListing listing) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    final result = await _repo.createOrder(listing: listing, flow: _flow);
    if (!mounted) return;
    setState(() => _busy = false);
    if (result.isFail) {
      setState(() => _error = result.message);
      return;
    }
    final order = result.value!;
    context.push('/customer/kontrakan/bayar/${order.id}');
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Detail Kontrakan')),
      body: FutureBuilder<Result<KontrakanListing>>(
        future: _future,
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const SewaanLoading(message: 'Memuat kontrakan...');
          }
          final result = snapshot.data;
          if (result is Fail<KontrakanListing>) {
            return SewaanErrorView(
              message: result.message,
              onRetry: () =>
                  setState(() => _future = _repo.getListing(widget.listingId)),
            );
          }
          final listing =
              (result as Ok<KontrakanListing>?)?.value;
          if (listing == null) {
            return const SewaanEmptyState(
              icon: Icons.home,
              title: 'Kontrakan tidak ditemukan',
              subtitle: 'Mungkin listing sudah dihapus pemiliknya.',
            );
          }
          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              if (listing.photos.isNotEmpty)
                SizedBox(
                  height: 220,
                  child: PageView.builder(
                    itemCount: listing.photos.length,
                    itemBuilder: (context, index) => ClipRRect(
                      borderRadius: BorderRadius.circular(12),
                      child: Image.network(
                        listing.photos[index],
                        fit: BoxFit.cover,
                        errorBuilder: (_, _, _) => const Center(
                          child: Icon(Icons.home, size: 48),
                        ),
                      ),
                    ),
                  ),
                ),
              const SizedBox(height: 12),
              Text(
                listing.title,
                style: Theme.of(context).textTheme.titleLarge,
              ),
              const SizedBox(height: 4),
              Text(
                '${formatRupiah(listing.price)} ${listing.pricePeriodLabel}',
                style: const TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                listing.surveyReady
                    ? 'Siap disurvei'
                    : 'Tidak disurvei dulu — langsung bayar',
                style: TextStyle(
                  color: Theme.of(context).colorScheme.primary,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 12),
              const Text(
                'Alamat',
                style: TextStyle(fontWeight: FontWeight.bold),
              ),
              Text(listing.address),
              const SizedBox(height: 12),
              const Text(
                'Deskripsi',
                style: TextStyle(fontWeight: FontWeight.bold),
              ),
              Text(listing.description),
              const SizedBox(height: 16),
              const Text(
                'Pilih alur sewa',
                style: TextStyle(fontWeight: FontWeight.bold),
              ),
              RadioGroup<String>(
                groupValue: _flow,
                onChanged: (v) => setState(() => _flow = v ?? 'survey'),
                child: Column(
                  children: [
                    RadioListTile<String>(
                      title: const Text('Survei dulu'),
                      subtitle: const Text(
                        'Bayar dulu lewat aplikasi, lalu datang melihat '
                        'kontrakan. Uang ditahan SEWAAN; bila tidak cocok, '
                        'refund penuh.',
                      ),
                      value: 'survey',
                    ),
                    RadioListTile<String>(
                      title: const Text('Bayar langsung'),
                      subtitle: const Text(
                        'Sudah yakin dari foto dan deskripsi — langsung '
                        'sepakati sewa tanpa survei.',
                      ),
                      value: 'direct',
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 8),
              Text(
                'Anda membayar ${formatRupiah(listing.price)}. Biaya layanan '
                'SEWAAN (${formatRupiah(kontrakanServiceFee(listing.price))}) '
                'dipotong dari pemilik, bukan dari Anda.',
                style: Theme.of(context).textTheme.bodySmall,
              ),
              const SizedBox(height: 8),
              Text(
                'Alur: ${kontrakanFlowLabel(_flow)}',
                style: Theme.of(context).textTheme.bodySmall,
              ),
              if (_error != null) ...[
                const SizedBox(height: 12),
                Text(_error!, style: const TextStyle(color: Colors.red)),
              ],
              const SizedBox(height: 16),
              PrimaryButton(
                label: 'Sewa Kontrakan',
                onPressed: () => _createOrder(listing),
                isLoading: _busy,
                icon: Icons.home,
              ),
              const SizedBox(height: 8),
              const Text(
                'Pembayaran kontrakan hanya lewat aplikasi (transfer manual), '
                'tanpa tunai. Jangan membayar di luar aplikasi.',
                style: TextStyle(fontSize: 14),
              ),
            ],
          );
        },
      ),
    );
  }
}
