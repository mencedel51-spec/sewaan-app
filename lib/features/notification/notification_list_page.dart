// SEWAAN — Daftar notifikasi in-app.
// Sumber: tabel notifications. Push jarak jauh (FCM) BELUM AKTIF —
// notifikasi tampil di sini + local notification saat aplikasi aktif.
// Build 68: error tampil + coba lagi (bukan "Belum ada"), tanggal
// tampil, ketuk baris menuju halaman relevan, dan notifikasi
// ditandai dibaca per baris yang benar-benar diketuk — bukan
// semuanya begitu halaman dibuka.
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import '../../app/app_flavor.dart';
import '../../core/date_format.dart';
import '../../core/errors.dart';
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

  /// Id yang sudah diketuk di sesi ini (tampil sebagai dibaca
  /// tanpa memuat ulang seluruh daftar).
  final Set<String> _readIds = {};

  @override
  void initState() {
    super.initState();
    _items = _fetch();
  }

  Future<List<Map<String, dynamic>>> _fetch() async {
    final rows = await SewaanSupabase.client
        .from('notifications')
        .select()
        .order('created_at', ascending: false)
        .limit(50);
    return (rows as List).cast<Map<String, dynamic>>();
  }

  Future<void> _reload() async {
    final future = _fetch();
    if (mounted) setState(() => _items = future);
    await future;
  }

  /// Tujuan ketuk satu baris notifikasi. Selalu ada tujuan nyata
  /// (bukan pajangan): pesanan/chat/bantuan sesuai tipe, sisanya
  /// ke daftar pesanan.
  String _routeFor(Map<String, dynamic> item) {
    final type = item['type'] as String?;
    final bookingId = item['booking_id'] as String?;
    final isPartner = AppFlavorConfig.isPartner;
    if (type == 'verification') {
      return isPartner ? '/partner/verifikasi' : '/admin/verifikasi-mitra';
    }
    if (type == 'payout') {
      return isPartner ? '/partner/dompet' : '/admin/pencairan';
    }
    if (type == 'chat' || type == 'support' || type == 'admin') {
      return isPartner ? '/partner/chat/bantuan' : '/customer/chat/bantuan';
    }
    if (type == 'complaint') {
      return isPartner ? '/partner/chat/bantuan' : '/customer/pengaduan';
    }
    if (bookingId != null && bookingId.isNotEmpty) {
      return isPartner
          ? '/partner/pesanan/$bookingId'
          : '/customer/pesanan/$bookingId';
    }
    return isPartner ? '/partner/pesanan' : '/customer/pesanan';
  }

  Future<void> _open(Map<String, dynamic> item) async {
    final id = item['id'] as String?;
    if (id != null && (item['is_read'] as bool?) != true) {
      // Tandai dibaca hanya baris ini; gagal tidak menghalangi
      // navigasi.
      setState(() => _readIds.add(id));
      try {
        await markNotificationsRead([id]);
      } catch (_) {
        // Tetap lanjut membuka tujuannya.
      }
    }
    if (!mounted) return;
    context.push(_routeFor(item));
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
          if (snapshot.hasError) {
            return SewaanErrorView(
              message:
                  'Notifikasi belum bisa dimuat. '
                  '${SewaanErrorMessages.from(snapshot.error)}',
              onRetry: _reload,
            );
          }
          final items = snapshot.data ?? const [];
          if (items.isEmpty) {
            return const SewaanEmptyState(
              icon: Icons.notifications_none,
              title: 'Belum ada notifikasi',
              subtitle:
                  'Pembaruan pesanan dan pembayaran akan tampil di sini.',
            );
          }
          return RefreshIndicator(
            onRefresh: _reload,
            child: ListView.builder(
              physics: const AlwaysScrollableScrollPhysics(),
              itemCount: items.length,
              itemBuilder: (context, index) {
                final item = items[index];
                final isRead =
                    ((item['is_read'] as bool?) ?? false) ||
                    _readIds.contains(item['id']);
                final dateLabel = formatJadwalDariIso(
                  item['created_at'] as String?,
                );
                return ListTile(
                  leading: Icon(
                    isRead
                        ? Icons.notifications_none
                        : Icons.notifications_active,
                    color: isRead
                        ? Theme.of(context).colorScheme.onSurfaceVariant
                        : Theme.of(context).colorScheme.primary,
                  ),
                  title: Text(
                    item['title'] as String? ?? 'Notifikasi SEWAAN',
                    style: TextStyle(
                      fontWeight:
                          isRead ? FontWeight.normal : FontWeight.bold,
                    ),
                  ),
                  subtitle: Text(
                    [
                      if ((item['body'] as String?)?.isNotEmpty ?? false)
                        item['body'] as String,
                      dateLabel,
                    ].join('\n'),
                  ),
                  isThreeLine: true,
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => _open(item),
                );
              },
            ),
          );
        },
      ),
    );
  }
}
