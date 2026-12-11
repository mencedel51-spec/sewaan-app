// SEWAAN — Daftar notifikasi in-app (scaffold; logika penuh Phase 10).
// Sumber: tabel notifications. Push jarak jauh (FCM) BELUM AKTIF —
// notifikasi tampil di sini + local notification saat aplikasi aktif.
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import '../../core/notification_inbox.dart';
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
    _items = _load();
  }

  /// Muat daftar, lalu tandai yang belum dibaca sebagai dibaca
  /// (Phase 28 — menutup TODO Phase 10) dan muat ulang sekali
  /// supaya status dibaca langsung terlihat. Gagal menandai tidak
  /// boleh menghalangi daftar tampil.
  Future<List<Map<String, dynamic>>> _load() async {
    final rows = await _fetch();
    final unreadIds = rows
        .where((r) => (r['is_read'] as bool?) != true)
        .map((r) => r['id'] as String)
        .toList();
    if (unreadIds.isEmpty) return rows;
    try {
      await markNotificationsRead(unreadIds);
    } catch (_) {
      return rows;
    }
    return _fetch();
  }

  Future<List<Map<String, dynamic>>> _fetch() async {
    final rows = await SewaanSupabase.client
        .from('notifications')
        .select()
        .order('created_at', ascending: false)
        .limit(50);
    return (rows as List).cast<Map<String, dynamic>>();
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
                // Ketuk notifikasi mitra baru (0036) -> Verifikasi
                // Mitra admin; tipe lain informatif saja.
                onTap: () {
                  final route = notificationTapRoute(
                    item['type'] as String?,
                  );
                  if (route != null) context.push(route);
                },
              );
            },
          );
        },
      ),
    );
  }
}
