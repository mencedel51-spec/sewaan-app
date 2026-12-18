// SEWAAN — Bagikan SEWAAN + FAQ/Bantuan.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

class ShareFaqPage extends StatefulWidget {
  const ShareFaqPage({super.key});
  @override
  State<ShareFaqPage> createState() => _ShareFaqPageState();
}

class _ShareFaqPageState extends State<ShareFaqPage> {
  bool _large = false;

  static const _link = 'https://mencedel51-spec.github.io/sewaan-app/';

  @override
  Widget build(BuildContext context) {
    // Kalikan scaler sistem, jangan menimpanya (S-19): ukuran
    // font aksesibilitas HP warga tetap dihormati.
    final systemScaler = MediaQuery.textScalerOf(context);
    return MediaQuery(
      data: MediaQuery.of(context).copyWith(
        textScaler: _large
            ? TextScaler.linear(systemScaler.scale(1) * 1.4)
            : systemScaler,
      ),
      child: Scaffold(
      appBar: AppBar(title: const Text('Bagikan & Bantuan')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          SwitchListTile(
            title: const Text('Mode tulisan besar'),
            value: _large,
            onChanged: (v) => setState(() => _large = v),
          ),
          const Text(
            'Cara Pesan',
            style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
          ),
          const Text(
            '1. Pilih layanan di Beranda.\n'
            '2. Pilih mitra, lihat harga dan ulasan.\n'
            '3. Isi alamat, patokan, dan jadwal.\n'
            '4. Bayar tunai setelah selesai atau QRIS.\n'
            '5. Beri penilaian setelah pekerjaan beres. '
            'Garansi 7 hari — kerjaan kurang beres? '
            'Diperbaiki gratis.',
          ),
          const SizedBox(height: 16),
          const Text(
            'Bagikan SEWAAN ke warga Kampung Sewan. Satu aplikasi, '
            'semua kebutuhan.',
          ),
          const SizedBox(height: 12),
          SelectableText(_link),
          const SizedBox(height: 8),
          FilledButton.icon(
            icon: const Icon(Icons.copy),
            label: const Text('Salin Tautan Unduh'),
            onPressed: () async {
              await Clipboard.setData(const ClipboardData(text: _link));
              if (!context.mounted) return;
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(content: Text('Tautan tersalin.')),
              );
            },
          ),
          const SizedBox(height: 24),
          Text('Tanya Jawab', style: Theme.of(context).textTheme.titleLarge),
          const ExpansionTile(
            title: Text('Bagaimana cara pesan?'),
            children: [
              ListTile(
                title: Text(
                  'Pilih layanan, pilih mitra, isi alamat dan jadwal, '
                  'lalu pesan. Mitra menerima dan datang ke rumah Anda.',
                ),
              ),
            ],
          ),
          const ExpansionTile(
            title: Text('Bayar bagaimana?'),
            children: [
              ListTile(
                title: Text(
                  'Tunai setelah pekerjaan selesai, atau QRIS. '
                  'Harga sudah termasuk peralatan dan bahan standar.',
                ),
              ),
            ],
          ),
          const ExpansionTile(
            title: Text('Kalau hasil kerja kurang beres?'),
            children: [
              ListTile(
                title: Text(
                  'Garansi 7 hari — kerjaan kurang beres? Diperbaiki '
                  'gratis. Lapor lewat Pengaduan di aplikasi.',
                ),
              ),
            ],
          ),
          const ExpansionTile(
            title: Text('Laundry antar jemput bagaimana?'),
            children: [
              ListTile(
                title: Text(
                  'Pilih mitra laundry dan slot jemput. Kurir menjemput '
                  'kantong berlabel, ditimbang berfoto, dicuci, lalu '
                  'diantar kembali bersih.',
                ),
              ),
            ],
          ),
          const ExpansionTile(
            title: Text('Kontrakan bagaimana?'),
            children: [
              ListTile(
                title: Text(
                  'Survei dulu gratis, cocok baru bayar. QRIS ditahan '
                  'SEWAAN sampai serah terima kunci, atau tunai '
                  'langsung ke pemilik saat serah terima kunci.',
                ),
              ),
            ],
          ),
        ],
      ),
      ),
    );
  }
}
