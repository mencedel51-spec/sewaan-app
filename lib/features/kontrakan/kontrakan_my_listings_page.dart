// SEWAAN MITRA — Listing kontrakan saya (Phase 16).
//
// Mitra terverifikasi memasang listing kontrakan di sini: foto, deskripsi
// lengkap, harga, siap disurvei. Bila kontrakan sudah terisi, pemilik
// menonaktifkan listing supaya pelanggan tidak kecewa. Menampilkan juga
// tautan ke panduan mitra dan ke pesanan kontrakan untuk listing ini.
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../core/money.dart';
import '../../data/models/kontrakan_listing.dart';
import '../../data/repositories/kontrakan_repository.dart';
import '../../data/repositories/partner_repository.dart';
import '../../widgets/loading.dart';

class KontrakanMyListingsPage extends StatefulWidget {
  const KontrakanMyListingsPage({super.key});

  @override
  State<KontrakanMyListingsPage> createState() =>
      _KontrakanMyListingsPageState();
}

class _KontrakanMyListingsPageState extends State<KontrakanMyListingsPage> {
  final _repo = KontrakanRepository();
  final _partnerRepo = PartnerRepository();
  late Future<_Loaded> _future;
  final Set<String> _busyIds = {};

  @override
  void initState() {
    super.initState();
    _future = _load();
  }

  Future<_Loaded> _load() async {
    final profile = await _partnerRepo.myProfile();
    if (profile.isFail || profile.value == null) {
      throw Exception(profile.message ?? 'Profil mitra tidak ditemukan.');
    }
    final partnerId = profile.value!['id'] as String;
    final listings = await _repo.myListings(partnerId);
    if (listings.isFail) throw Exception(listings.message);
    return _Loaded(
      partnerId: partnerId,
      listings: listings.value ?? const [],
    );
  }

  Future<void> _reload() async {
    final future = _load();
    if (mounted) setState(() => _future = future);
    await future;
  }

  Future<void> _toggleActive(_Loaded loaded, KontrakanListing listing) async {
    if (_busyIds.contains(listing.id)) return;
    setState(() => _busyIds.add(listing.id));
    final result = await _repo.updateListing(listing.id, {
      'is_active': !listing.isActive,
    });
    if (!mounted) return;
    setState(() => _busyIds.remove(listing.id));
    if (result.isFail) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(result.message ?? 'Gagal.')));
      return;
    }
    _reload();
  }

  Future<void> _delete(_Loaded loaded, KontrakanListing listing) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Hapus listing?'),
        content: Text(
          'Listing "${listing.title}" akan dihapus. Pesanan yang sudah ada '
          'tetap tercatat.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Batal'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Hapus'),
          ),
        ],
      ),
    );
    if (confirm != true || !mounted || _busyIds.contains(listing.id)) {
      return;
    }
    setState(() => _busyIds.add(listing.id));
    final result = await _repo.deleteListing(listing.id);
    if (!mounted) return;
    setState(() => _busyIds.remove(listing.id));
    if (result.isFail) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(result.message ?? 'Gagal.')));
      return;
    }
    _reload();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Kontrakan Saya'),
        actions: [
          IconButton(
            icon: const Icon(Icons.help_outline),
            tooltip: 'Panduan Mitra Kontrakan',
            onPressed: () => context.push('/partner/kontrakan/panduan'),
          ),
          IconButton(
            icon: const Icon(Icons.receipt_long),
            tooltip: 'Pesanan Kontrakan',
            onPressed: () => context.push('/partner/kontrakan/pesanan'),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () async {
          await context.push('/partner/kontrakan/baru');
          if (mounted) await _reload();
        },
        icon: const Icon(Icons.add),
        label: const Text('Tambah Listing'),
      ),
      body: RefreshIndicator(
        onRefresh: _reload,
        child: FutureBuilder<_Loaded>(
          future: _future,
          builder: (context, snapshot) {
            if (snapshot.connectionState == ConnectionState.waiting) {
              return const SewaanLoading(message: 'Memuat listing...');
            }
            if (snapshot.hasError) {
              final raw = snapshot.error.toString();
              return ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                children: [
                  SizedBox(
                    height: 420,
                    child: SewaanErrorView(
                      message: raw.startsWith('Exception: ')
                          ? raw.substring('Exception: '.length)
                          : 'Listing belum bisa dimuat. Coba lagi ya.',
                      onRetry: _reload,
                    ),
                  ),
                ],
              );
            }
            final loaded = snapshot.data;
            if (loaded == null || loaded.listings.isEmpty) {
              return ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                children: const [
                  SizedBox(
                    height: 420,
                    child: SewaanEmptyState(
                      icon: Icons.home,
                      title: 'Belum ada listing kontrakan',
                      subtitle:
                          'Ketuk "Tambah Listing" untuk memasang '
                          'kontrakan: foto, deskripsi lengkap, harga, '
                          'dan status siap disurvei. Baca panduan '
                          'mitra dulu bila belum yakin.',
                    ),
                  ),
                ],
              );
            }
            return ListView.builder(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.all(16),
              itemCount: loaded.listings.length,
              itemBuilder: (context, index) {
                final listing = loaded.listings[index];
                return Card(
                  child: ListTile(
                    leading: listing.photos.isNotEmpty
                        ? ClipRRect(
                            borderRadius: BorderRadius.circular(8),
                            child: Image.network(
                              listing.photos.first,
                              width: 56,
                              height: 56,
                              fit: BoxFit.cover,
                              errorBuilder: (_, _, _) =>
                                  const Icon(Icons.home, size: 32),
                            ),
                          )
                        : const Icon(Icons.home, size: 32),
                    title: Text(listing.title),
                    subtitle: Text(
                      '${formatRupiah(listing.price)} '
                      '${listing.pricePeriodLabel} • '
                      '${listing.isActive ? "Aktif" : "Nonaktif"} • '
                      '${listing.surveyReady ? "Siap disurvei" : "Tanpa survei"}',
                    ),
                    trailing: PopupMenuButton<String>(
                      enabled: !_busyIds.contains(listing.id),
                      onSelected: (value) async {
                        if (value == 'edit') {
                          await context
                              .push('/partner/kontrakan/${listing.id}/edit');
                          if (mounted) await _reload();
                        } else if (value == 'toggle') {
                          _toggleActive(loaded, listing);
                        } else if (value == 'delete') {
                          _delete(loaded, listing);
                        }
                      },
                      itemBuilder: (context) => [
                        const PopupMenuItem(
                          value: 'edit',
                          child: Text('Ubah'),
                        ),
                        PopupMenuItem(
                          value: 'toggle',
                          child: Text(
                            listing.isActive
                                ? 'Nonaktifkan (sudah terisi)'
                                : 'Aktifkan lagi',
                          ),
                        ),
                        const PopupMenuItem(
                          value: 'delete',
                          child: Text('Hapus'),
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

class _Loaded {
  const _Loaded({required this.partnerId, required this.listings});
  final String partnerId;
  final List<KontrakanListing> listings;
}
