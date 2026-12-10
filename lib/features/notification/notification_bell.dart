// SEWAAN — Lonceng notifikasi di AppBar (Phase 28).
//
// Menampilkan jumlah notifikasi belum dibaca (tabel notifications)
// sebagai badge. Ketuk -> buka halaman daftar notifikasi; kembali
// dari sana -> hitung ulang (halaman daftar menandai dibaca saat
// dibuka). Bila hitung gagal (mis. belum masuk / offline), lonceng
// tetap tampil tanpa badge — jangan sembunyikan jalan masuknya.
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../core/notification_inbox.dart';

class NotificationBell extends StatefulWidget {
  const NotificationBell({super.key, required this.route});

  /// Rute halaman daftar notifikasi untuk flavor ini, mis.
  /// '/customer/notifikasi' atau '/partner/notifikasi'.
  final String route;

  @override
  State<NotificationBell> createState() => _NotificationBellState();
}

class _NotificationBellState extends State<NotificationBell> {
  int? _unread;

  @override
  void initState() {
    super.initState();
    _reload();
  }

  Future<void> _reload() async {
    try {
      final count = await fetchUnreadNotificationCount();
      if (mounted) setState(() => _unread = count);
    } catch (_) {
      // Offline / belum masuk: lonceng tetap tampil tanpa badge.
      if (mounted) setState(() => _unread = 0);
    }
  }

  @override
  Widget build(BuildContext context) {
    final count = _unread ?? 0;
    final button = IconButton(
      icon: const Icon(Icons.notifications_none),
      tooltip: 'Notifikasi',
      onPressed: () async {
        await context.push(widget.route);
        await _reload();
      },
    );
    if (count <= 0) return button;
    return Badge(
      label: Text(count > 99 ? '99+' : '$count'),
      child: button,
    );
  }
}
