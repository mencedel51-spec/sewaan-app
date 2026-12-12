// SEWAAN — Dashboard admin (scaffold Phase 3; isi penuh Phase 7).
// Admin: pengguna, mitra + verifikasi, kategori, pesanan, komisi,
// pembayaran (termasuk konfirmasi transfer manual), pengaduan, laporan.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'admin_guard.dart';
import '../../data/repositories/emergency_alert_repository.dart';
import '../chat/chat_service.dart';
import '../auth/auth_provider.dart';

class AdminDashboardPage extends ConsumerWidget {
  const AdminDashboardPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Page-level admin gate: the router already redirects non-admins away
    // from /admin, this keeps the page itself from ever rendering for them.
    if (!isAdminRole(ref)) {
      return const AdminDeniedPage(title: 'Dashboard Admin SEWAAN');
    }
    final menu = [
      ('Pengguna', Icons.people, 'Kelola akun pelanggan, mitra, dan admin.'),
      (
        'Verifikasi Mitra',
        Icons.verified_user,
        'Periksa KTP dan dokumen mitra.',
      ),
      (
        'Chat Bantuan',
        Icons.chat_bubble_outline,
        'Baca dan balas pesan Bantuan dari pelanggan.',
      ),
      ('Kategori', Icons.category, 'Tambah dan atur kategori layanan.'),
      (
        'Atur Urutan Kategori',
        Icons.reorder,
        'Geser urutan layanan di Beranda (sort_order).',
      ),
      ('Pesanan', Icons.receipt_long, 'Lihat semua pesanan dan statusnya.'),
      (
        'Pembayaran',
        Icons.payments,
        'Konfirmasi transfer manual + rekonsiliasi.',
      ),
      ('Pengaduan', Icons.report_problem, 'Tangani pengaduan dan sengketa.'),
      (
        'Peringatan Darurat',
        Icons.warning_amber,
        'Mitra dalam situasi tidak aman — lokasi + tindak lanjut.',
      ),
      ('Laporan', Icons.bar_chart, 'Statistik dan laporan pendapatan.'),
      (
        'Laporan Mingguan',
        Icons.calendar_view_week,
        'Pesanan selesai, mitra baru, dan pengaduan minggu ini.',
      ),
      (
        'Pendaftaran Mitra',
        Icons.app_registration,
        'Buka/tutup pendaftaran mitra per kategori per wilayah.',
      ),
      (
        'Pengaturan Tampilan',
        Icons.display_settings,
        'Ubah teks banner, pengumuman, dan gambar banner Beranda.',
      ),
      (
        'Kontrakan',
        Icons.home,
        'Listing + escrow sewa kontrakan.',
      ),
      (
        'Antrean Pencairan',
        Icons.account_balance_wallet,
        'Transfer hasil QRIS ke rekening pencairan mitra.',
      ),
      (
        'Laundry Antar Jemput',
        Icons.local_laundry_service,
        'Pantau pesanan laundry + cairkan upah.',
      ),
      (
        'Pembaruan Aplikasi',
        Icons.system_update,
        'Versi terbaru + pengingat update untuk warga.',
      ),
    ];
    return Scaffold(
      appBar: AppBar(
        title: const Text('Dashboard Admin SEWAAN'),
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          tooltip: 'Kembali',
          onPressed: () {
            if (context.canPop()) {
              context.pop();
            } else {
              context.go('/');
            }
          },
        ),
        actions: [
          TextButton.icon(
            onPressed: () async {
              await ref.read(authServiceProvider).signOut();
              if (context.mounted) context.go('/auth/login');
            },
            icon: const Icon(Icons.logout, color: Colors.white),
            label: const Text('Keluar', style: TextStyle(color: Colors.white)),
          ),
        ],
      ),
      body: ListView.builder(
        padding: const EdgeInsets.all(20),
        itemCount: menu.length,
        itemBuilder: (context, index) {
          final item = menu[index];
          return Card(
            child: ListTile(
              leading: Icon(item.$2, size: 32),
              title: Text(item.$1),
              subtitle: Text(item.$3),
              // Badge hitungan belum dibaca/aktif di menu ini.
              trailing: item.$1 == 'Chat Bantuan'
                  ? _countBadge(
                      context,
                      ChatService.totalUnread(forAdmin: true),
                    )
                  : item.$1 == 'Peringatan Darurat'
                      ? _countBadge(
                          context,
                          EmergencyAlertRepository().countActiveAlerts(),
                        )
                      : const Icon(Icons.chevron_right),
              // TODO Phase 7: navigasi ke tiap modul admin.
              onTap: () {
                if (item.$1 == 'Atur Urutan Kategori') {
                  context.push('/admin/kategori-urutan');
                } else if (item.$1 == 'Verifikasi Mitra') {
                  context.push('/admin/verifikasi-mitra');
                } else if (item.$1 == 'Chat Bantuan') {
                  context.push('/admin/chat-bantuan');
                } else if (item.$1 == 'Pengguna') {
                  context.push('/admin/pengguna');
                } else if (item.$1 == 'Kategori') {
                  context.push('/admin/kategori');
                } else if (item.$1 == 'Pesanan') {
                  context.push('/admin/pesanan');
                } else if (item.$1 == 'Pembayaran') {
                  context.push('/admin/pembayaran');
                } else if (item.$1 == 'Pengaduan') {
                  context.push('/admin/pengaduan');
                } else if (item.$1 == 'Peringatan Darurat') {
                  context.push('/admin/peringatan-darurat');
                } else if (item.$1 == 'Laporan') {
                  context.push('/admin/laporan');
                } else if (item.$1 == 'Laporan Mingguan') {
                  context.push('/admin/laporan-mingguan');
                } else if (item.$1 == 'Pendaftaran Mitra') {
                  context.push('/admin/pendaftaran-mitra');
                } else if (item.$1 == 'Pengaturan Tampilan') {
                  context.push('/admin/pengaturan-tampilan');
                } else if (item.$1 == 'Kontrakan') {
                  context.push('/admin/kontrakan');
                } else if (item.$1 == 'Antrean Pencairan') {
                  context.push('/admin/pencairan');
                } else if (item.$1 == 'Laundry Antar Jemput') {
                  context.push('/admin/laundry');
                } else if (item.$1 == 'Pembaruan Aplikasi') {
                  context.push('/admin/pembaruan-aplikasi');
                }
              },
            ),
          );
        },
      ),
    );
  }

  /// Badge hitungan (pesan belum dibaca / peringatan aktif) + chevron.
  /// Dipakai menu Chat Bantuan dan Peringatan Darurat.
  Widget _countBadge(BuildContext context, Future<int> future) {
    return FutureBuilder<int>(
      future: future,
      builder: (context, snap) {
        final unread = snap.data ?? 0;
        return Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (unread > 0)
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 8,
                  vertical: 2,
                ),
                decoration: BoxDecoration(
                  color: Theme.of(context).colorScheme.error,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Text(
                  '$unread',
                  style: TextStyle(
                    color: Theme.of(context).colorScheme.onError,
                    fontSize: 12,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            const Icon(Icons.chevron_right),
          ],
        );
      },
    );
  }
}
