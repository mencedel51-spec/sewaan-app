// SEWAAN — Panduan mitra Sewa Kontrakan (halaman statis di SEWAAN MITRA).
//
// Isi dari PDF "Panduan Mitra Sewa Kontrakan" (10 Des 2026): alur lengkap
// 6 langkah, biaya layanan berjenjang (dipotong dari pemilik, hanya pada
// deal pertama), cara membuat listing, saat ada pelanggan, pencairan dana
// manual oleh admin, aturan penting (tanpa deposit, SEWAAN hanya wadah),
// tanya-jawab, dan daftar periksa sebelum listing tayang.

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
            'Prinsip utamanya sederhana: pelanggan membayar dulu lewat '
            'aplikasi, tanpa tunai. SEWAAN menahan dana itu sebagai pihak '
            'ketiga sampai pelanggan selesai survei dan menyatakan cocok. '
            'Jadi pemilik tidak perlu menagih langsung, dan pelanggan merasa '
            'aman.',
          ),
          SizedBox(height: 20),
          _Section(
            title: 'Alur lengkapnya',
            body:
                '1. Pasang listing — isi foto kontrakan, deskripsi lengkap, '
                'dan harga sewa di aplikasi mitra.\n\n'
                '2. Pelanggan memilih — survei dulu, atau langsung bayar '
                'untuk menyewa.\n\n'
                '3. Bayar lewat aplikasi — dana ditahan SEWAAN, belum '
                'diteruskan ke pemilik.\n\n'
                '4. Survei / deal — kalau survei dan cocok, deal berjalan. '
                'Kalau tidak cocok, uang pelanggan kembali penuh.\n\n'
                '5. Dana diteruskan — setelah deal, SEWAAN meneruskan dana '
                'ke pemilik dipotong biaya layanan.\n\n'
                '6. Selesai — serah terima kunci dilakukan pemilik dan '
                'penyewa. Simpan bukti percakapan di aplikasi.',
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
                'Penting: jangan menulis harga berbeda di luar aplikasi, dan '
                'jangan meminta pelanggan membayar tunai langsung ke pemilik. '
                'Semua pembayaran lewat aplikasi, supaya dana tercatat dan '
                'aman untuk kedua pihak.',
          ),
          _Section(
            title: 'Langkah 2 — Saat ada pelanggan',
            body:
                'Pelanggan memilih survei dulu:\n'
                '1. Pelanggan membayar lewat aplikasi, lalu memilih survei '
                'dulu.\n'
                '2. Sepakati waktu survei lewat aplikasi. Sambut pelanggan '
                'dan tunjukkan kontrakan apa adanya.\n'
                '3. Kalau pelanggan cocok, deal berjalan dan dana diteruskan '
                'ke pemilik dipotong biaya layanan.\n'
                '4. Kalau pelanggan tidak cocok, uang pelanggan kembali '
                'penuh tanpa potongan. Pemilik tidak dikenai biaya apa pun.\n\n'
                'Pelanggan langsung bayar:\n'
                '1. Pelanggan membayar lewat aplikasi tanpa survei lebih dulu.\n'
                '2. Setelah deal terkonfirmasi, SEWAAN meneruskan dana ke '
                'pemilik dipotong biaya layanan.\n'
                '3. Sepakati waktu serah terima kunci dan catat kondisi '
                'kontrakan saat serah terima.',
          ),
          _Section(
            title: 'Pencairan dana ke pemilik',
            body:
                'Dana diteruskan oleh admin SEWAAN secara manual setelah deal '
                'terkonfirmasi, dipotong biaya layanan. Pastikan nama dan '
                'nomor rekening/e-wallet yang diberikan ke admin sudah benar, '
                'supaya tidak salah kirim.',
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
                'Tidak. Uang pelanggan kembali penuh dari dana yang ditahan '
                'SEWAAN, dan pemilik tidak dipotong biaya apa pun. Kontrakan '
                'bisa ditawarkan lagi ke pelanggan berikutnya.\n\n'
                'Boleh pelanggan bayar tunai ke saya langsung?\n'
                'Tidak. Semua pembayaran lewat aplikasi. Di luar aplikasi, '
                'SEWAAN tidak bisa menahan dana, tidak bisa membantu refund, '
                'dan tidak punya catatan transaksinya.\n\n'
                'Kapan dana saya terima?\n'
                'Setelah deal terkonfirmasi, admin SEWAAN meneruskan dana '
                'secara manual ke pemilik, dipotong biaya layanan. Pastikan '
                'data rekening/e-wallet yang diberikan sudah benar.\n\n'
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
