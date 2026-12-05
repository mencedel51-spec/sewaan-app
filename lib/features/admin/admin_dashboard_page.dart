// SEWAAN — Dashboard admin (scaffold Phase 3; isi penuh Phase 7).
// Admin: pengguna, mitra + verifikasi, kategori, pesanan, komisi,
// pembayaran (termasuk konfirmasi transfer manual), pengaduan, laporan.
import 'package:flutter/material.dart';

class AdminDashboardPage extends StatelessWidget {
  const AdminDashboardPage({super.key});

  @override
  Widget build(BuildContext context) {
    final menu = [
      ('Pengguna', Icons.people, 'Kelola akun pelanggan, mitra, dan admin.'),
      ('Verifikasi Mitra', Icons.verified_user, 'Periksa KTP dan dokumen mitra.'),
      ('Kategori', Icons.category, 'Tambah dan atur kategori layanan.'),
      ('Pesanan', Icons.receipt_long, 'Lihat semua pesanan dan statusnya.'),
      ('Pembayaran', Icons.payments, 'Konfirmasi transfer manual + rekonsiliasi.'),
      ('Pengaduan', Icons.report_problem, 'Tangani pengaduan dan sengketa.'),
      ('Laporan', Icons.bar_chart, 'Statistik dan laporan pendapatan.'),
    ];
    return Scaffold(
      appBar: AppBar(title: const Text('Dashboard Admin SEWAAN')),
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
              // TODO Phase 7: navigasi ke tiap modul admin.
              onTap: () {},
            ),
          );
        },
      ),
    );
  }
}
