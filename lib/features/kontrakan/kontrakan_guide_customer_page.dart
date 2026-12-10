// SEWAAN — Panduan pelanggan Sewa Kontrakan (halaman statis di aplikasi).
//
// Isi dari PDF "Panduan Pelanggan Sewa Kontrakan" (10 Des 2026):
// cara mencari kontrakan, survei dulu atau bayar langsung, uang ditahan
// SEWAAN sebagai escrow, refund penuh bila survei tidak cocok, tanpa
// deposit, biaya layanan ditanggung pemilik (bukan pelanggan).

import 'package:flutter/material.dart';

class KontrakanGuideCustomerPage extends StatelessWidget {
  const KontrakanGuideCustomerPage({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Cara Sewa Kontrakan')),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: const [
          Text(
            'Cara Sewa Kontrakan',
            style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold),
          ),
          SizedBox(height: 8),
          Text(
            'Pembayaran kontrakan selalu lewat aplikasi SEWAAN, tidak tunai '
            'langsung ke pemilik. Uang Anda ditahan dulu oleh SEWAAN sebagai '
            'pihak ketiga, dan baru diteruskan ke pemilik setelah deal '
            'disepakati.',
          ),
          SizedBox(height: 20),
          _Section(
            number: '1',
            title: 'Mencari kontrakan',
            body:
                'Di Beranda aplikasi SEWAAN, pilih kategori Sewa Kontrakan. '
                'Periksa foto, deskripsi, dan harga setiap kontrakan, '
                'termasuk keterangan apakah kontrakan siap disurvei. Ketuk '
                'kontrakan pilihan Anda untuk melanjutkan.',
          ),
          _Section(
            number: '2',
            title: 'Pilih alurnya: survei dulu atau bayar langsung',
            body:
                'A. Survei dulu — Anda membayar lewat aplikasi, lalu datang '
                'melihat kontrakan secara langsung sebelum memutuskan. Selama '
                'survei belum selesai, uang Anda tetap ditahan SEWAAN dan '
                'belum diteruskan ke pemilik.\n\n'
                'B. Bayar langsung — Jika sudah yakin dari foto dan deskripsi, '
                'Anda bisa langsung menyepakati sewa tanpa survei. Pembayaran '
                'tetap lewat aplikasi, tanpa tunai ke pemilik.',
          ),
          _Section(
            number: '3',
            title: 'Apa yang terjadi dengan uang Anda',
            body:
                '1. Anda membayar lewat aplikasi. Ikuti metode pembayaran '
                'yang tampil di aplikasi saat checkout. Jangan membayar tunai '
                'atau transfer langsung ke pemilik di luar aplikasi.\n\n'
                '2. SEWAAN menahan uangnya sebagai pihak ketiga. Pemilik '
                'belum menerima uang tersebut selama kesepakatan belum final.\n\n'
                '3. Deal disepakati, uang diteruskan. Setelah Anda menyatakan '
                'cocok dan deal disepakati, SEWAAN meneruskan uang sewa ke '
                'pemilik. Biaya layanan SEWAAN dipotong dari bagian pemilik, '
                'bukan ditambahkan ke harga yang Anda bayar.',
          ),
          _Section(
            number: '4',
            title: 'Jika survei tidak cocok',
            body:
                'Kalau setelah survei kontrakan ternyata tidak cocok, '
                'sampaikan lewat aplikasi bahwa Anda tidak melanjutkan. Uang '
                'yang Anda bayarkan akan dikembalikan PENUH, tanpa potongan. '
                'Karena uang Anda sejak awal ditahan SEWAAN dan belum '
                'diteruskan ke pemilik, pengembaliannya tidak bergantung pada '
                'pemilik kontrakan.',
          ),
          _Section(
            number: '5',
            title: 'Hal yang perlu diketahui',
            body:
                '• Tidak ada deposit. Anda hanya membayar harga sewa yang '
                'tertera.\n\n'
                '• Biaya layanan bukan beban pelanggan. Biaya layanan SEWAAN '
                'dipotong dari pemilik kontrakan. Harga yang Anda lihat '
                'adalah harga yang Anda bayar.\n\n'
                '• Peran SEWAAN. SEWAAN adalah wadah perantara: mempertemukan '
                'pelanggan dengan pemilik, menahan uang sewa sampai deal '
                'disepakati, dan memutuskan pengembalian uang bila survei '
                'tidak cocok.\n\n'
                '• Selalu lewat aplikasi. Pembayaran di luar aplikasi tidak '
                'ditahan SEWAAN, sehingga tidak bisa dikembalikan melalui '
                'SEWAAN bila terjadi masalah.',
          ),
          SizedBox(height: 8),
          Text(
            'Singkatnya: pilih kontrakan, tentukan survei dulu atau bayar '
            'langsung, bayar lewat aplikasi, dan uang Anda aman ditahan '
            'SEWAAN sampai Anda menyatakan cocok.',
            style: TextStyle(fontWeight: FontWeight.w600),
          ),
        ],
      ),
    );
  }
}

class _Section extends StatelessWidget {
  const _Section({
    required this.number,
    required this.title,
    required this.body,
  });

  final String number;
  final String title;
  final String body;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '$number. $title',
            style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 4),
          Text(body),
        ],
      ),
    );
  }
}
