import '../../core/service_icon.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../app/theme.dart';
import '../../core/money.dart';
import '../../core/result.dart';
import '../../core/sewa_label.dart';
import '../../data/models/category.dart';
import '../../data/models/service.dart';
import '../../data/repositories/category_repository.dart';
import '../../data/repositories/service_repository.dart';
import '../../widgets/loading.dart';

/// Phase 5: list of services in one main category (including its
/// subcategories). Service names are shown with the display-only
/// "Sewa ..." label; the seeded names in Supabase are not changed.
class ServiceListPage extends StatefulWidget {
  const ServiceListPage({required this.categorySlug, super.key});

  final String categorySlug;

  @override
  State<ServiceListPage> createState() => _ServiceListPageState();
}

class _ServiceListPageState extends State<ServiceListPage> {
  final _categories = CategoryRepository();
  final _services = ServiceRepository();
  late Future<_Loaded> _future;
  String? _selectedSubcategoryId;

  @override
  void initState() {
    super.initState();
    _future = _load();
  }

  Future<_Loaded> _load() async {
    final categoryResult = await _categories.bySlug(widget.categorySlug);
    final Category category;
    switch (categoryResult) {
      case Ok(:final value):
        category = value;
      case Fail(:final message):
        throw Exception(message);
    }
    final subsResult = await _categories.subCategories(category.id);
    final List<Category> subcategories;
    switch (subsResult) {
      case Ok(:final value):
        subcategories = value;
      case Fail(:final message):
        throw Exception(message);
    }
    final servicesResult = await _services.servicesForMainCategory(category.id);
    final List<Service> services;
    switch (servicesResult) {
      case Ok(:final value):
        services = value;
      case Fail(:final message):
        throw Exception(message);
    }
    return _Loaded(category: category, subcategories: subcategories, services: services);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Pilih Layanan')),
      body: FutureBuilder<_Loaded>(
        future: _future,
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) {
            return const SewaanLoading(message: 'Memuat layanan...');
          }
          if (snapshot.hasError || !snapshot.hasData) {
            return SewaanErrorView(
              message: 'Tidak bisa memuat layanan. Periksa internet Anda.',
onRetry: () {
                final future = _load();
                setState(() {
                  _future = future;
                });
              },
            );
          }
          final loaded = snapshot.data!;
          final visible = _selectedSubcategoryId == null
              ? loaded.services
              : loaded.services.where((s) => s.categoryId == _selectedSubcategoryId).toList();
          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Text(
                sewaLabel(loaded.category.name),
                style: Theme.of(context).textTheme.titleLarge,
              ),
              if (loaded.category.description != null) ...[
                const SizedBox(height: 4),
                Text(loaded.category.description!),
              ],
              if (loaded.subcategories.isNotEmpty) ...[
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  children: [
                    ChoiceChip(
                      label: const Text('Semua'),
                      selected: _selectedSubcategoryId == null,
                      onSelected: (_) => setState(() => _selectedSubcategoryId = null),
                    ),
                    for (final sub in loaded.subcategories)
                      ChoiceChip(
                        label: Text(sub.name),
                        selected: _selectedSubcategoryId == sub.id,
                        onSelected: (_) => setState(() => _selectedSubcategoryId = sub.id),
                      ),
                  ],
                ),
              ],
              const SizedBox(height: 12),
              if (visible.isEmpty)
                const SewaanEmptyState(
                  icon: Icons.search_off,
                  title: 'Belum ada layanan',
                  subtitle: 'Belum ada layanan di kategori ini. Mitra akan menambahkannya.',
                )
              else
                for (final service in visible)
                  Card(
                    child: ListTile(
                      leading: Icon(sewaanServiceIcon(service.name), color: SewaanColors.emerald),
                      title: Text(sewaLabel(service.name)),
                      subtitle: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '${service.description ?? 'Layanan ${service.name}'}${service.unitText != null ? ' \u00b7 ${service.unitText}' : ''}',
                            maxLines: 3,
                            overflow: TextOverflow.ellipsis,
                          ),
                          const SizedBox(height: 4),
                          Text(
                            'Mulai ${formatRupiah(service.basePrice)}',
                            style: Theme.of(context)
                                .textTheme
                                .bodyMedium
                                ?.copyWith(fontWeight: FontWeight.bold),
                          ),
                        ],
                      ),
                      onTap: () => context.push('/customer/layanan/${service.id}'),
                    ),
                  ),
            ],
          );
        },
      ),
    );
  }
}

class _Loaded {
  const _Loaded({required this.category, required this.subcategories, required this.services});
  final Category category;
  final List<Category> subcategories;
  final List<Service> services;
}
