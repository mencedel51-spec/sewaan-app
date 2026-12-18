// SEWAAN — Panduan mitra Sewa Kontrakan (halaman statis di SEWAAN MITRA).
//
// Alur final 11 Des 2026 (0037+0038): pelanggan survei dulu
// GRATIS; setelah cocok bayar dua jalur — QRIS ditahan SEWAAN,
// atau tunai langsung ke pemilik saat serah terima kunci
// tercatat aman di aplikasi. Tidak ada tunai ke admin (operasi online).
// Pemilik wajib terverifikasi KTP.

import 'package:flutter/material.dart';

class KontrakanGuidePartnerPage extends StatelessWidget {
  const KontrakanGuidePartnerPage({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Panduan Mitra Kontrakan')),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: const [
          Text(
            'Panduan Mitra Kontrakan',
            style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold),
          ),
          SizedBox(height: 8),
          Text(
            'Prinsip utamanya sederhana: pelanggan survei dulu gratis, '
            'tanpa bayar apa pun. Kalau cocok, pelanggan membayar ke '
            'QRIS yang ditahan SEWAAN sampai serah terima kunci, atau '
            'tunai langsung ke pemilik saat kunci diserahkan. Jadi '
            'pelanggan berani '
            'datang survei, dan pemilik tidak perlu menagih langsung.',
          ),
          SizedBox(height: 20),
          _Section(
            title: 'Alur lengkapnya',
            body:
                '1. Pasang listing — isi foto kontrakan, deskripsi lengkap, '
                'dan harga sewa di aplikasi mitra.\n\n'
                '2. Pelanggan memilih — survei dulu gratis, atau langsung '
                'bayar untuk menyewa.\n\n'
                '3. Survei — sepakati jadwal lewat aplikasi, tunjukkan '
                'kontrakan apa adanya. Belum ada uang bergerak.\n\n'
                '4. Cocok lalu bayar — QRIS ditahan SEWAAN, atau tunai '
                'langsung ke pemilik saat serah terima kunci, tercatat '
                'aman di aplikasi. Tidak '
                'cocok = selesai, tanpa biaya untuk siapa pun.\n\n'
                '5. Serah terima kunci — sepakati waktu dan catat kondisi '
                'kontrakan bersama penyewa.\n\n'
                '6. Dana diteruskan — setelah serah terima kunci, admin '
                'SEWAAN meneruskan dana ke pemilik (tunai/transfer) '
                'dipotong biaya layanan.',
          ),
          _Section(
            title: 'Biaya layanan',
            body:
                'Biaya layanan dipotong dari pemilik, hanya pada deal '
                'pertama, dan hanya kalau deal benar-benar terjadi. Kalau '
                'pelanggan batal setelah survei, tidak ada potongan apa pun.\n\n'
                '• Sewa sampai Rp500.000 → Rp20.000\n'
                '• Sewa Rp500.001 – Rp1.000.000 → Rp30.000\n'
                '• Sewa di atas Rp1.000.000 → Rp50.000\n\n'
                'Contoh: harga sewa Rp750.000 per bulan. Biaya layanannya '
                'Rp30.000, jadi pemilik menerima Rp720.000 pada deal pertama.\n\n'
                'Yang tidak dikenai biaya: memasang listing kontrakan; '
                'pelanggan yang survei lalu tidak jadi menyewa; refund ke '
                'pelanggan.',
          ),
          _Section(
            title: 'Langkah 1 — Membuat listing kontrakan',
            body:
                'Foto kontrakan: foto tampak depan dan jalan di depannya; '
                'foto ruang utama, kamar tidur, dapur, dan kamar mandi; foto '
                'kondisi air, listrik/token, dan area parkir bila ada. Ambil '
                'foto di siang hari, apa adanya. Jangan memakai foto '
                'kontrakan lain.\n\n'
                'Deskripsi lengkap: alamat area dan patokan terdekat '
                '(misalnya dekat masjid, sekolah, atau jalan utama); jumlah '
                'kamar, kamar mandi, dapur, dan luas bangunan bila tahu; '
                'fasilitas: air (PAM/sumur), listrik berapa watt, parkir '
                'motor/mobil, pagar, dan lain-lain; aturan pemilik, misalnya '
                'boleh bawa keluarga, hewan, atau usaha kecil; kondisi yang '
                'perlu diketahui sejak awal.\n\n'
                'Harga dan kesiapan survei: tulis harga sewa yang jelas, '
                'misalnya per bulan atau per tahun. Tandai kontrakan siap '
                'disurvei bila memang bisa didatangi pelanggan. Bila '
                'kontrakan sudah terisi, segera ubah statusnya supaya '
                'pelanggan tidak kecewa.\n\n'
                'Penting: jangan menulis harga berbeda di luar aplikasi. '
                'Pembayaran hanya dua jalur resmi: QRIS ditahan SEWAAN, '
                'atau tunai langsung ke pemilik saat serah terima kunci '
                'setelah survei (konfirmasi dua pihak + foto di aplikasi, '
                'admin memverifikasi online). Pemilik wajib terverifikasi '
                'KTP sebelum listing tayang.',
          ),
          _Section(
            title: 'Langkah 2 — Saat ada pelanggan',
            body:
                'Pelanggan memilih survei dulu (gratis):\n'
                '1. Pesanan masuk berstatus menunggu survei — pelanggan '
                'belum membayar apa pun.\n'
                '2. Sepakati jadwal survei lewat aplikasi (fitur jadwal + '
                'chat). Sambut pelanggan dan tunjukkan kontrakan apa '
                'adanya.\n'
                '3. Kalau pelanggan cocok, ia membayar via QRIS ditahan '
                'SEWAAN, atau tunai langsung ke Anda saat serah terima '
                'kunci.\n'
                '4. Kalau pelanggan tidak cocok, pesanan batal bersih. '
                'Tidak ada uang bergerak dan pemilik tidak dikenai biaya '
                'apa pun.\n\n'
                'Pelanggan langsung bayar:\n'
                '1. Pelanggan membayar via QRIS tanpa survei lebih dulu.\n'
                '2. Uang ditahan SEWAAN sampai serah terima kunci.\n'
                '3. Sepakati waktu serah terima kunci dan catat kondisi '
                'kontrakan saat serah terima, lalu admin meneruskan dana '
                'ke pemilik dipotong biaya layanan.',
          ),
          _Section(
            title: 'Pencairan dana ke pemilik',
            body:
                'Dana diteruskan oleh admin SEWAAN secara manual setelah '
                'serah terima kunci, dipotong biaya layanan — tunai atau '
                'transfer, sesuai kesepakatan dengan admin. Bila transfer, '
                'pastikan nama dan nomor rekening/e-wallet yang diberikan '
                'ke admin sudah benar, supaya tidak salah kirim.',
          ),
          _Section(
            title: 'Aturan penting yang perlu diketahui',
            body:
                'Tanpa deposit. Untuk saat ini SEWAAN tidak memakai uang '
                'deposit/jaminan.\n\n'
                'SEWAAN adalah wadah/perantara. SEWAAN menahan uang sewa dan '
                'memutuskan refund, tetapi bukan penjamin kerusakan kontrakan. '
                'Bila ada kerusakan atau masalah selama masa sewa, laporkan '
                'lewat menu Pengaduan di aplikasi dan sertakan foto. Jaga '
                'komunikasi tetap di dalam aplikasi, supaya ada bukti bila '
                'terjadi perselisihan.',
          ),
          _Section(
            title: 'Tanya-jawab singkat',
            body:
                'Pelanggan survei tapi tidak jadi, saya rugi?\n'
                'Tidak. Survei gratis dan belum ada uang bergerak; pemilik '
                'tidak dipotong biaya apa pun. Kontrakan bisa ditawarkan '
                'lagi ke pelanggan berikutnya.\n\n'
                'Boleh pelanggan bayar tunai ke saya langsung?\n'
                'Boleh, HANYA saat serah terima kunci setelah survei: '
                'tukar uang dan kunci bersamaan, lalu Anda dan penyewa '
                'sama-sama konfirmasi di aplikasi + unggah foto serah '
                'terima/kwitansi. Admin memverifikasi dari dashboard. '
                'Biaya layanan Anda dibayar ke admin maks 3 hari; '
                'lewat itu listing dibekukan sampai lunas. Di luar momen '
                'itu — apalagi sebelum survei — pembayaran langsung '
                'bukan transaksi SEWAAN dan tidak dilindungi.\n\n'
                'Kapan dana saya terima?\n'
                'Setelah serah terima kunci, admin SEWAAN meneruskan dana '
                'secara manual ke pemilik (tunai/transfer), dipotong biaya '
                'layanan. Pastikan data rekening/e-wallet yang diberikan '
                'sudah benar.\n\n'
                'Kontrakan saya sudah terisi, bagaimana?\n'
                'Segera ubah status listing supaya tidak lagi ditawarkan.\n\n'
                'Ada kerusakan selama masa sewa?\n'
                'Laporkan lewat menu Pengaduan dan sertakan foto. Perlu '
                'diingat, saat ini tidak ada deposit, dan SEWAAN berperan '
                'sebagai perantara, bukan penjamin kerusakan.',
          ),
          _Section(
            title: 'Daftar periksa sebelum listing tayang',
            body:
                '• Foto depan, ruang utama, kamar, dapur, dan kamar mandi '
                'sudah diunggah.\n'
                '• Deskripsi lengkap: area, kamar, fasilitas air/listrik, '
                'parkir, dan aturan pemilik.\n'
                '• Harga sewa jelas (per bulan/per tahun).\n'
                '• Status siap disurvei sudah ditandai.\n'
                '• Data rekening/e-wallet untuk pencairan sudah benar.\n\n'
                'Kalau ada yang belum jelas, tanyakan lewat menu Bantuan di '
                'aplikasi. Lebih baik bertanya dulu daripada salah langkah.',
          ),
        ],
      ),
    );
  }
}

class _Section extends StatelessWidget {
  const _Section({required this.title, required this.body});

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
            title,
            style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 4),
          Text(body),
        ],
      ),
    );
  }
}
