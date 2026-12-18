// SEWAAN — Panduan pelanggan Sewa Kontrakan (halaman statis di aplikasi).
//
// Alur final 11 Des 2026 (0037+0038): survei dulu GRATIS; setelah
// cocok bayar dua jalur — QRIS ditahan SEWAAN, atau tunai langsung
// ke pemilik saat serah terima kunci tercatat aman di aplikasi. Tidak ada
// tunai ke admin (operasi online). Pemilik terverifikasi KTP.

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
            'Survei dulu gratis, bayar belakangan. Anda melihat kontrakan '
            'secara langsung sebelum mengeluarkan uang sepeser pun. Kalau '
            'cocok, ada dua cara bayar: QRIS yang ditahan SEWAAN sampai '
            'serah terima kunci, atau tunai langsung ke pemilik saat '
            'kunci diserahkan.',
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
            title: 'Pilih alurnya: survei dulu (gratis) atau bayar langsung',
            body:
                'A. Survei dulu — GRATIS, tanpa bayar apa pun. Sepakati '
                'jadwal survei dengan pemilik lewat aplikasi, datang '
                'melihat kontrakan secara langsung, lalu putuskan. Tidak '
                'cocok? Selesai begitu saja, tidak ada uang yang bergerak.\n\n'
                'B. Bayar langsung — Jika sudah yakin dari foto dan '
                'deskripsi, Anda bisa langsung membayar tanpa survei. '
                'Pembayaran tetap ke SEWAAN, bukan langsung ke pemilik.',
          ),
          _Section(
            number: '3',
            title: 'Setelah cocok: cara membayar',
            body:
                '1. QRIS, uang ditahan SEWAAN — scan kode QR SEWAAN di '
                'aplikasi, isi nominal persis harga sewa, lalu ketuk '
                '"Saya Sudah Bayar". Admin memverifikasi, uang ditahan '
                'SEWAAN sampai serah terima kunci, lalu diteruskan ke '
                'pemilik dipotong biaya layanan dari bagian pemilik — '
                'bukan ditambahkan ke harga yang Anda bayar. Deal batal '
                'sebelum kunci serah terima = refund penuh.\n\n'
                '2. Tunai langsung ke pemilik saat serah terima kunci, '
                'tercatat aman di aplikasi — hanya setelah survei, tukar uang '
                'dan kunci bersamaan, lalu Anda menekan "Saya sudah bayar '
                'tunai ke pemilik", pemilik menekan "Saya sudah terima '
                'uang dan serahkan kunci", dan foto bukti diunggah. '
                'Admin memverifikasi dari dashboard dan pesanan selesai '
                'dengan catatan resmi untuk kedua pihak.\n\n'
                'Penting, jujur apa adanya: pilihan 2 tanpa uang ditahan, '
                'jadi tanpa refund SEWAAN. Perlindungannya berupa '
                'pencegahan: survei dulu, tukar uang-kunci bersamaan, '
                'tercatat di aplikasi, dan pemilik terverifikasi KTP. '
                'Pembayaran sebelum survei atau tanpa catatan aplikasi '
                'bukan transaksi SEWAAN dan tidak dilindungi — jangan '
                'pernah transfer DP ke siapa pun sebelum survei.',
          ),
          _Section(
            number: '4',
            title: 'Jika survei tidak cocok',
            body:
                'Kalau setelah survei kontrakan ternyata tidak cocok, '
                'nyatakan lewat aplikasi bahwa Anda tidak melanjutkan. '
                'Karena survei gratis dan Anda belum membayar apa pun, '
                'tidak ada uang yang perlu dikembalikan — pesanan selesai '
                'begitu saja.\n\n'
                'Bila Anda sudah membayar via QRIS lalu deal batal '
                'sebelum serah terima kunci, uang yang ditahan SEWAAN '
                'dikembalikan PENUH, tanpa potongan.',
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
                '• Pemilik terverifikasi KTP. Pemilik kontrakan di SEWAAN '
                'sudah diverifikasi KTP-nya oleh admin sebelum bisa '
                'memasang listing.\n\n'
                '• Peran SEWAAN. SEWAAN adalah wadah perantara: '
                'mempertemukan pelanggan dengan pemilik, menahan uang sewa '
                'sampai serah terima kunci, dan memutuskan pengembalian '
                'uang bila deal batal.\n\n'
                '• Selalu lewat SEWAAN. Pembayaran di luar alur SEWAAN '
                'tidak ditahan dan tidak bisa dikembalikan melalui SEWAAN '
                'bila terjadi masalah.',
          ),
          SizedBox(height: 8),
          Text(
            'Singkatnya: pilih kontrakan, survei dulu gratis, kalau cocok '
            'bayar via QRIS ditahan SEWAAN atau tunai ke pemilik saat '
            'kunci diserahkan. Jangan transfer DP sebelum survei.',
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
