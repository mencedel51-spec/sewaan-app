// SEWAAN - Search (pencarian) on the consumer Home.
//
// Type a word such as "kuli" or "pijit" and the page searches the
// shared catalogue: categories, services and partners (partner_profiles).
// Matching is case-insensitive substring on name/display name. With 0
// services/partners in the cloud the page honestly says there is
// nothing to find yet instead of inventing results.

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../core/result.dart';
import '../../core/supabase_client.dart';
import '../../data/models/category.dart';
import '../../data/repositories/category_repository.dart';

import 'package:latlong2/latlong.dart';

import '../maps/live_location_service.dart';

/// A search field for the Home page: typing and submitting opens the
/// full search page with the query.
class HomeSearchBar extends StatefulWidget {
  const HomeSearchBar({super.key});

  @override
  State<HomeSearchBar> createState() => _HomeSearchBarState();
}

class _HomeSearchBarState extends State<HomeSearchBar> {
  final _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return TextField(
      controller: _controller,
      textInputAction: TextInputAction.search,
      decoration: InputDecoration(
        hintText: 'Cari layanan atau mitra, contoh: kuli, pijit',
        prefixIcon: const Icon(Icons.search),
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
        contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      ),
      onSubmitted: (q) {
        if (q.trim().isEmpty) return;
        context.push('/customer/cari?q=${Uri.encodeComponent(q.trim())}');
      },
    );
  }
}

class SearchPage extends StatefulWidget {
  final String initialQuery;
  const SearchPage({super.key, this.initialQuery = ''});

  @override
  State<SearchPage> createState() => _SearchPageState();
}

class _SearchPageState extends State<SearchPage> {
  late final TextEditingController _controller;
  Future<List<_SearchResults>>? _future;
  bool _sortNearest = false;
  LatLng? _nearestPoint;
  bool _distanceBusy = false;
  String? _distanceError;
  String _lastQuery = '';

  Future<void> _sortByDistance() async {
    // Urut terdekat hanya masuk akal setelah ada kata kunci;
    // tanpa kata kunci hasilnya mitra apa pun (K-01).
    if (_controller.text.trim().isEmpty) return;
    setState(() {
      _distanceBusy = true;
      _distanceError = null;
    });
    try {
      final position = await LiveLocationService().currentPosition();
      if (!mounted) return;
      setState(() {
        _nearestPoint = LatLng(position.latitude, position.longitude);
        _sortNearest = true;
        _distanceBusy = false;
        _future = _search(_controller.text.trim());
      });
    } on LocationPermissionException catch (e) {
      if (!mounted) return;
      setState(() {
        _distanceError = e.message;
        _distanceBusy = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _distanceError =
            'Tidak dapat mengambil lokasi Anda. Periksa GPS lalu coba lagi.';
        _distanceBusy = false;
      });
    }
  }

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.initialQuery);
    if (widget.initialQuery.trim().isNotEmpty) {
      _lastQuery = widget.initialQuery.trim();
      _future = _search(_lastQuery);
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  /// Escape wildcard ilike supaya % dan _ dari warga dicari apa
  /// adanya, bukan jadi pola (T-15).
  static String _escapeIlike(String value) => value
      .replaceAll('\\', '\\\\')
      .replaceAll('%', '\\%')
      .replaceAll('_', '\\_');

  Future<List<_SearchResults>> _search(String query) async {
    final q = query.toLowerCase();
    final pattern = '%${_escapeIlike(query)}%';
    final client = SewaanSupabase.client;
    // Error pencarian TIDAK ditelan jadi "tidak ketemu" (K-01):
    // kegagalan query dilempar ke FutureBuilder yang menampilkan
    // pesan error + tombol Coba Lagi.
    final catResult = await CategoryRepository().mainCategories();
    if (catResult is Fail<List<Category>>) {
      throw Exception(catResult.message);
    }
    final categories = (catResult as Ok<List<Category>>).value
        .where((c) => c.name.toLowerCase().contains(q))
        .toList();
    final s = await client
        .from('services')
        .select('id, name, slug, description, base_price')
        .ilike('name', pattern)
        .eq('is_active', true)
        .limit(20);
    final services = List<Map<String, dynamic>>.from(s as List);
    List<Map<String, dynamic>> partners;
    if (_sortNearest && _nearestPoint != null) {
      final rows = await client.rpc(
        'nearest_partners',
        params: {
          'p_lat': _nearestPoint!.latitude,
          'p_lng': _nearestPoint!.longitude,
          // Ambil lebih banyak lalu saring kata kunci di sini:
          // mode terdekat tetap harus cocok dengan kata kunci.
          'p_limit': 100,
        },
      );
      partners = List<Map<String, dynamic>>.from(rows as List)
          .where(
            (p) => ((p['display_name'] as String?) ?? '')
                .toLowerCase()
                .contains(q),
          )
          .take(20)
          .toList();
    } else {
      final p = await client
          .from('partner_profiles')
          .select('id, display_name, bio, rating_avg, rating_count')
          .ilike('display_name', pattern)
          .eq('verification_status', 'verified')
          .limit(20);
      partners = List<Map<String, dynamic>>.from(p as List);
    }
    // Rute /customer/mitra/:id menerima id PENAWARAN
    // (partner_services.id), bukan id profil mitra (K-01). Ambil
    // satu penawaran aktif milik tiap mitra hasil pencarian.
    if (partners.isNotEmpty) {
      final partnerIds = partners
          .map((p) => p['id'] as String)
          .toList();
      final offers = await client
          .from('partner_services')
          .select('id, partner_id')
          .inFilter('partner_id', partnerIds)
          .eq('is_available', true)
          .isFilter('deleted_at', null);
      final offerByPartner = <String, String>{};
      for (final row in offers as List) {
        final map = row as Map<String, dynamic>;
        offerByPartner.putIfAbsent(
          map['partner_id'] as String,
          () => map['id'] as String,
        );
      }
      for (final p in partners) {
        p['offer_id'] = offerByPartner[p['id']];
      }
    }
    return [
      _SearchResults(kind: 'Kategori', categories: categories),
      _SearchResults(kind: 'Layanan', services: services),
      _SearchResults(kind: 'Mitra', partners: partners),
    ];
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Cari layanan / mitra')),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(16),
            child: TextField(
              controller: _controller,
              autofocus: true,
              textInputAction: TextInputAction.search,
              decoration: InputDecoration(
                hintText: 'Contoh: kuli, pijit',
                prefixIcon: const Icon(Icons.search),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
              onChanged: (_) => setState(() {}),
              onSubmitted: (q) {
                if (q.trim().isEmpty) return;
                _lastQuery = q.trim();
                final future = _search(_lastQuery);
                setState(() {
                  _future = future;
                });
              },
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
            child: Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed:
                        _distanceBusy || _controller.text.trim().isEmpty
                        ? null
                        : _sortByDistance,
                    icon: const Icon(Icons.near_me_outlined),
                    label: Text(
                      _sortNearest
                          ? 'Diurutkan dari yang terdekat (perkiraan)'
                          : 'Urutkan dari yang terdekat',
                    ),
                  ),
                ),
              ],
            ),
          ),
          if (_distanceError != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
              child: Text(
                _distanceError!,
                style: const TextStyle(color: Colors.red),
              ),
            ),
          Expanded(
            child: _future == null
                ? const Center(
                    child: Padding(
                      padding: EdgeInsets.all(24),
                      child: Text(
                        'Ketik kata kunci, contoh "kuli" atau "pijit", lalu tekan Cari.',
                        textAlign: TextAlign.center,
                      ),
                    ),
                  )
                : FutureBuilder<List<_SearchResults>>(
                    future: _future,
                    builder: (context, snap) {
                      if (snap.connectionState == ConnectionState.waiting) {
                        return const Center(child: CircularProgressIndicator());
                      }
                      if (snap.hasError) {
                        return Center(
                          child: Padding(
                            padding: const EdgeInsets.all(24),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Text(
                                  'Pencarian gagal. Periksa internet Anda, lalu coba lagi.',
                                  textAlign: TextAlign.center,
                                ),
                                const SizedBox(height: 12),
                                FilledButton(
                                  onPressed: () {
                                    final future = _search(_lastQuery);
                                    setState(() => _future = future);
                                  },
                                  child: const Text('Coba Lagi'),
                                ),
                              ],
                            ),
                          ),
                        );
                      }
                      final groups = snap.data ?? [];
                      final total = groups.fold<int>(0, (n, g) => n + g.count);
                      if (total == 0) {
                        return const Center(
                          child: Padding(
                            padding: EdgeInsets.all(24),
                            child: Text(
                              'Tidak ketemu. Coba kata lain ya.',
                              textAlign: TextAlign.center,
                            ),
                          ),
                        );
                      }
                      return ListView(
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                        children: [
                          for (final g in groups)
                            if (g.count > 0) ...[
                              Text(
                                g.kind,
                                style: Theme.of(context).textTheme.titleMedium,
                              ),
                              const SizedBox(height: 4),
                              for (final c in g.categories)
                                Card(
                                  child: ListTile(
                                    leading: const Icon(Icons.category),
                                    title: Text(c.name),
                                    subtitle: Text(c.description ?? ''),
                                    onTap: () => context.push(
                                      '/customer/kategori/${Uri.encodeComponent(c.slug)}',
                                    ),
                                  ),
                                ),
                              for (final s in g.services)
                                Card(
                                  child: ListTile(
                                    leading: const Icon(Icons.build),
                                    title: Text((s['name'] as String?) ?? '-'),
                                    subtitle: Text(
                                      (s['description'] as String?) ?? '',
                                    ),
                                    onTap: () => context.push(
                                      "/customer/layanan/${s['id']}",
                                    ),
                                  ),
                                ),
                              for (final p in g.partners)
                                Card(
                                  child: ListTile(
                                    leading: const Icon(Icons.person),
                                    title: Text(
                                      (p['display_name'] as String?) ?? '-',
                                    ),
                                    subtitle: Text(
                                      'Rating ${(p['rating_avg'] as num?)?.toStringAsFixed(1) ?? '-'} (${p['rating_count'] ?? 0} ulasan)',
                                    ),
                                    onTap: () {
                                      final offerId = p['offer_id'] as String?;
                                      if (offerId == null) {
                                        ScaffoldMessenger.of(context)
                                            .showSnackBar(
                                              const SnackBar(
                                                content: Text(
                                                  'Mitra ini belum punya layanan aktif.',
                                                ),
                                              ),
                                            );
                                        return;
                                      }
                                      context.push(
                                        '/customer/mitra/$offerId',
                                      );
                                    },
                                  ),
                                ),
                              const SizedBox(height: 12),
                            ],
                        ],
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}

class _SearchResults {
  final String kind;
  final List<Category> categories;
  final List<Map<String, dynamic>> services;
  final List<Map<String, dynamic>> partners;
  const _SearchResults({
    required this.kind,
    this.categories = const [],
    this.services = const [],
    this.partners = const [],
  });
  int get count => categories.length + services.length + partners.length;
}
