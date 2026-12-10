// SEWAAN — Daftar kontrakan untuk pelanggan (Phase 16).
//
// Kategori rental pertama: "Sewa Kontrakan" di menu pelanggan. Menampilkan
// listing AKTIF saja; tiap kartu: foto pertama, judul, harga, siap
// disurvei atau tidak, alamat singkat. Bila tabel belum ada di cloud
// (migrasi 0022 belum di-push), tampil pesan jujur, bukan layar kosong.
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../core/money.dart';
import '../../core/result.dart';
import '../../data/models/kontrakan_listing.dart';
import '../../data/repositories/kontrakan_repository.dart';
import '../../widgets/loading.dart';

class KontrakanListPage extends StatefulWidget {
  const KontrakanListPage({super.key});

  @override
  State<KontrakanListPage> createState() => _KontrakanListPageState();
}

class _KontrakanListPageState extends State<KontrakanListPage> {
  final _repo = KontrakanRepository();
  late Future<Result<List<KontrakanListing>>> _future;

  @override
  void initState() {
    super.initState();
    _future = _repo.activeListings();
  }

  Future<void> _reload() async {
    setState(() => _future = _repo.activeListings());
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Sewa Kontrakan'),
        actions: [
          IconButton(
            icon: const Icon(Icons.help_outline),
            tooltip: 'Cara Sewa Kontrakan',
            onPressed: () => context.push('/customer/kontrakan/panduan'),
          ),
          IconButton(
            icon: const Icon(Icons.receipt_long),
            tooltip: 'Pesanan Kontrakan Saya',
            onPressed: () => context.push('/customer/kontrakan/pesanan'),
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: _reload,
        child: FutureBuilder<Result<List<KontrakanListing>>>(
          future: _future,
          builder: (context, snapshot) {
            if (snapshot.connectionState == ConnectionState.waiting) {
              return const SewaanLoading(message: 'Memuat kontrakan...');
            }
            final result = snapshot.data;
            if (result is Fail<List<KontrakanListing>>) {
              return SewaanErrorView(
                message:
                    'Tidak bisa memuat kontrakan. ${result.message}\n\n'
                    'Bila baru pertama kali, tanyakan ke admin apakah '
                    'migrasi kontrakan sudah di-push ke cloud.',
                onRetry: _reload,
              );
            }
            final listings = (result as Ok<List<KontrakanListing>>?)?.value ??
                const <KontrakanListing>[];
            if (listings.isEmpty) {
              return const SewaanEmptyState(
                icon: Icons.home,
                title: 'Belum ada kontrakan',
                subtitle:
                    'Belum ada kontrakan yang ditawarkan. Coba lagi nanti, '
                    'atau buka panduan untuk tahu cara menyewa.',
              );
            }
            return ListView.builder(
              padding: const EdgeInsets.all(16),
              itemCount: listings.length,
              itemBuilder: (context, index) {
                final listing = listings[index];
                return Card(
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    onTap: () =>
                        context.push('/customer/kontrakan/${listing.id}'),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (listing.photos.isNotEmpty)
                          Image.network(
                            listing.photos.first,
                            height: 180,
                            width: double.infinity,
                            fit: BoxFit.cover,
                            errorBuilder: (_, _, _) => const SizedBox(
                              height: 120,
                              child: Center(
                                child: Icon(Icons.home, size: 48),
                              ),
                            ),
                          )
                        else
                          const SizedBox(
                            height: 120,
                            child: Center(
                              child: Icon(Icons.home, size: 48),
                            ),
                          ),
                        Padding(
                          padding: const EdgeInsets.all(12),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                listing.title,
                                style: Theme.of(context)
                                    .textTheme
                                    .titleMedium,
                              ),
                              const SizedBox(height: 4),
                              Text(
                                '${formatRupiah(listing.price)} '
                                '${listing.pricePeriodLabel}',
                                style: const TextStyle(
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                listing.address,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                              const SizedBox(height: 4),
                              Text(
                                listing.surveyReady
                                    ? 'Siap disurvei'
                                    : 'Tidak disurvei dulu',
                                style: TextStyle(
                                  color: Theme.of(context).colorScheme.primary,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              },
            );
          },
        ),
      ),
    );
  }
}
