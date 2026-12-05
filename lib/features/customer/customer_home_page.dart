// SEWAAN — Beranda pelanggan (scaffold Phase 3; isi penuh Phase 5).
// Alur pesan standar (Phase 1 §9.1): kategori -> layanan -> mitra ->
// alamat + jadwal -> rincian biaya -> bayar -> lacak status.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../data/models/category.dart';
import '../../data/repositories/category_repository.dart';
import '../../widgets/loading.dart';
import '../../widgets/sewaan_logo.dart';

class CustomerHomePage extends ConsumerStatefulWidget {
  const CustomerHomePage({super.key});
  @override
  ConsumerState<CustomerHomePage> createState() => _CustomerHomePageState();
}

class _CustomerHomePageState extends ConsumerState<CustomerHomePage> {
  late Future<List<Category>> _categories;

  @override
  void initState() {
    super.initState();
    _categories = CategoryRepository().mainCategories().then((r) {
      if (r.isFail) throw Exception(r.message);
      return r.value!;
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Row(
          children: [
            SewaanLogo(size: 36),
            SizedBox(width: 8),
            Text('SEWAAN'),
          ],
        ),
      ),
      body: FutureBuilder<List<Category>>(
        future: _categories,
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const SewaanLoading(message: 'Memuat layanan...');
          }
          if (snapshot.hasError) {
            return SewaanErrorView(
              message: 'Tidak bisa memuat layanan. Periksa internet Anda.',
              onRetry: () => setState(() {
                _categories = CategoryRepository().mainCategories().then((r) {
                  if (r.isFail) throw Exception(r.message);
                  return r.value!;
                });
              }),
            );
          }
          final categories = snapshot.data ?? const [];
          if (categories.isEmpty) {
            return const SewaanEmptyState(
              icon: Icons.home_repair_service,
              title: 'Belum ada layanan',
              subtitle: 'Kategori layanan akan tampil di sini setelah admin mengaturnya.',
            );
          }
          return GridView.builder(
            padding: const EdgeInsets.all(20),
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 2,
              mainAxisSpacing: 12,
              crossAxisSpacing: 12,
              childAspectRatio: 1.25,
            ),
            itemCount: categories.length,
            itemBuilder: (context, index) {
              final category = categories[index];
              return Card(
                child: InkWell(
                  // TODO Phase 5: ke daftar layanan kategori ini.
                  onTap: () {},
                  borderRadius: BorderRadius.circular(16),
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(Icons.home_repair_service,
                            size: 32, color: Theme.of(context).colorScheme.primary),
                        const Spacer(),
                        Text(category.name,
                            style: Theme.of(context).textTheme.titleMedium),
                        if (category.description != null)
                          Text(category.description!,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: Theme.of(context).textTheme.bodyMedium),
                      ],
                    ),
                  ),
                ),
              );
            },
          );
        },
      ),
      bottomNavigationBar: BottomNavigationBar(
        currentIndex: 0,
        items: const [
          BottomNavigationBarItem(icon: Icon(Icons.home), label: 'Beranda'),
          BottomNavigationBarItem(icon: Icon(Icons.receipt_long), label: 'Pesanan'),
          BottomNavigationBarItem(icon: Icon(Icons.person), label: 'Profil'),
        ],
        // TODO Phase 5: navigasi tab Pesanan + Profil.
        onTap: (_) {},
      ),
    );
  }
}
