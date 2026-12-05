// SEWAAN — Beranda mitra (scaffold Phase 3; isi penuh Phase 6).
// Mitra: atur profil/jasa/harga/area, status online/offline,
// terima/tolak order, selesaikan pekerjaan, lihat pendapatan.
import 'package:flutter/material.dart';

class PartnerHomePage extends StatelessWidget {
  const PartnerHomePage({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Mitra SEWAAN')),
      body: const Padding(
        padding: EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Selamat datang, Mitra!',
                style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold)),
            SizedBox(height: 8),
            Text('Di sini Anda mengatur jasa, harga, area layanan, dan '
                'menerima pesanan. Modul mitra diisi penuh di Phase 6.'),
            SizedBox(height: 24),
            // TODO Phase 6: saklar online/offline, daftar order masuk,
            // kartu pendapatan, tombol atur jasa & harga.
            Card(
              child: ListTile(
                leading: Icon(Icons.pending_actions),
                title: Text('Order masuk'),
                subtitle: Text('Belum ada order. Nyalakan status online '
                    'setelah profil Anda terverifikasi.'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
