// SEWAAN - Category order control (owner/admin only).
//
// The owner moves service categories up/down on the Home page. The
// order is the categories.sort_order column (migration 0001, seeded
// 1-11) and the Home page already lists categories ordered by
// sort_order (CategoryRepository.mainCategories). This control only
// changes sort_order values - nothing else about the seed data.
//
// RLS check (migration 0002): the policy categories_admin_all is
// FOR ALL USING (is_admin()) WITH CHECK (is_admin()), so an admin
// session CAN update sort_order. No new migration was needed for this.
// A non-admin session gets the update error shown here.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'admin_guard.dart';

import '../../core/result.dart';
import '../../core/supabase_client.dart';
import '../../data/models/category.dart';
import '../../data/repositories/category_repository.dart';

class CategoryOrderPage extends ConsumerStatefulWidget {
  const CategoryOrderPage({super.key});

  @override
  ConsumerState<CategoryOrderPage> createState() => _CategoryOrderPageState();
}

class _CategoryOrderPageState extends ConsumerState<CategoryOrderPage> {
  late Future<Result<List<Category>>> _future;
  String? _busyId;

  @override
  void initState() {
    super.initState();
    _future = CategoryRepository().mainCategories();
  }

  Future<void> _move(List<Category> items, int index, int delta) async {
    final other = index + delta;
    if (other < 0 || other >= items.length) return;
    final a = items[index];
    final b = items[other];
    setState(() => _busyId = a.id);
    try {
      final client = SewaanSupabase.client;
      // Swap the two sort_order values (two updates, same admin session).
      await client.from('categories').update({'sort_order': b.sortOrder}).eq('id', a.id);
      await client.from('categories').update({'sort_order': a.sortOrder}).eq('id', b.id);
      if (!mounted) return;
      setState(() {
        _busyId = null;
        _future = CategoryRepository().mainCategories();
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('${a.name} dipindah ${delta < 0 ? 'ke atas' : 'ke bawah'}.')),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _busyId = null);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Urutan gagal diubah: $e')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    // Page-level admin gate behind the router redirect; the saving the order is enforced server-side by the categories_admin_all RLS policy.
    if (!isAdminRole(ref)) {
      return const AdminDeniedPage(title: 'Atur Urutan Kategori');
    }
    return Scaffold(
      appBar: AppBar(title: const Text('Atur Urutan Kategori')),
      body: FutureBuilder<Result<List<Category>>>(
        future: _future,
        builder: (context, snap) {
          if (snap.connectionState == ConnectionState.waiting) {
            return const Center(child: CircularProgressIndicator());
          }
          final result = snap.data;
          if (result is Fail<List<Category>>) {
            return Center(child: Text(result.message));
          }
          final items = (result as Ok<List<Category>>).value;
          if (items.isEmpty) {
            return const Center(
              child: Padding(
                padding: EdgeInsets.all(24),
                child: Text('Belum ada kategori di cloud.'),
              ),
            );
          }
          return Column(
            children: [
              const Padding(
                padding: EdgeInsets.all(16),
                child: Text(
                  'Urutan di bawah ini adalah urutan tampil di Beranda (sort_order). '
                  'Geser dengan tombol naik/turun. Urutan default adalah urutan seed (1-11) sampai Anda mengubahnya di sini.',
                ),
              ),
              Expanded(
                child: ListView.builder(
                  itemCount: items.length,
                  itemBuilder: (context, i) {
                    final c = items[i];
                    final busy = _busyId == c.id;
                    return Card(
                      margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                      child: ListTile(
                        leading: CircleAvatar(child: Text('${c.sortOrder}')),
                        title: Text(c.name),
                        subtitle: Text(c.description ?? ''),
                        trailing: busy
                            ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
                            : Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  IconButton(
                                    icon: const Icon(Icons.arrow_upward),
                                    tooltip: 'Naik',
                                    onPressed: i == 0 ? null : () => _move(items, i, -1),
                                  ),
                                  IconButton(
                                    icon: const Icon(Icons.arrow_downward),
                                    tooltip: 'Turun',
                                    onPressed: i == items.length - 1 ? null : () => _move(items, i, 1),
                                  ),
                                ],
                              ),
                      ),
                    );
                  },
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}
