// SEWAAN — Daftar notifikasi in-app (scaffold; logika penuh Phase 10).
// Sumber: tabel notifications. Push jarak jauh (FCM) BELUM AKTIF —
// notifikasi tampil di sini + local notification saat aplikasi aktif.
import 'package:flutter/material.dart';
import '../../core/supabase_client.dart';
import '../../widgets/loading.dart';

class NotificationListPage extends StatefulWidget {
  const NotificationListPage({super.key});
  @override
  State<NotificationListPage> createState() => _NotificationListPageState();
}

class _NotificationListPageState extends State<NotificationListPage> {
  late Future<List<Map<String, dynamic>>> _items;

  @override
  void initState() {
    super.initState();
    _items = SewaanSupabase.client
        .from('notifications')
        .select()
        .order('created_at', ascending: false)
        .limit(50)
        .then((rows) => (rows as List).cast<Map<String, dynamic>>());
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Notifikasi')),
      body: FutureBuilder<List<Map<String, dynamic>>>(
        future: _items,
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const SewaanLoading(message: 'Memuat notifikasi...');
          }
          final items = snapshot.data ?? const [];
          if (items.isEmpty) {
            return const SewaanEmptyState(
              icon: Icons.notifications_none,
              title: 'Belum ada notifikasi',
              subtitle: 'Pembaruan pesanan dan pembayaran akan tampil di sini.',
            );
          }
          return ListView.builder(
            itemCount: items.length,
            itemBuilder: (context, index) {
              final item = items[index];
              final isRead = (item['is_read'] as bool?) ?? false;
              return ListTile(
                leading: Icon(
                  Icons.notifications,
                  color: isRead ? Colors.grey : Theme.of(context).colorScheme.primary,
                ),
                title: Text(item['title'] as String? ?? ''),
                subtitle: Text(item['body'] as String? ?? ''),
                // TODO Phase 10: tandai dibaca saat dibuka.
                onTap: () {},
              );
            },
          );
        },
      ),
    );
  }
}
