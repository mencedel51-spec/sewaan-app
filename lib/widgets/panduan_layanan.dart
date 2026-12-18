// SEWAAN — Panduan dua sisi tiap layanan di dalam aplikasi
// (perintah Riki 14 Des 2026 08:15 WIB). Gambar panduan
// pelanggan di detail layanan, panduan mitra di layar mitra.
import 'package:flutter/material.dart';

String? panduanAsset(String serviceName, {required bool mitra}) {
  final n = serviceName.toLowerCase();
  final side = mitra ? 'mitra' : 'pelanggan';
  String? key;
  if (n.contains('urut') || n.contains('pijit')) {
    key = 'urut';
  } else if (n.contains('bekam')) {
    key = 'bekam';
  } else if (n.contains('les privat')) {
    key = 'les-privat';
  } else if (n.contains('mengaji')) {
    key = 'les-mengaji';
  } else if (n.contains('bersih rumah') || n.contains('art')) {
    key = mitra && n.contains('art') ? 'art' : 'bersih-rumah';
  } else if (n.contains('ngantri obat') || n.contains('ambil obat')) {
    key = 'ngantri-obat';
  } else if (n.contains('disuruh')) {
    key = 'disuruh-apa-aja';
  } else if (n.contains('lansia')) {
    key = 'jaga-lansia';
  } else if (n.contains('laundry')) {
    key = 'laundry';
  } else if (n.contains('kontrakan')) {
    key = 'kontrakan';
  } else if (n.contains('mekanik')) {
    key = 'mekanik';
  } else if (n.contains('jahit') || n.contains('permak')) {
    key = 'jahit';
  }
  if (key == null) return null;
  if (key == 'art' && !mitra)
    return 'assets/panduan/bersih-rumah-pelanggan.jpg';
  return 'assets/panduan/$key-$side.jpg';
}

class PanduanLayanan extends StatelessWidget {
  const PanduanLayanan({
    super.key,
    required this.serviceName,
    required this.mitra,
  });

  final String serviceName;
  final bool mitra;

  @override
  Widget build(BuildContext context) {
    final asset = panduanAsset(serviceName, mitra: mitra);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              mitra ? 'Panduan Mitra' : 'Panduan Pelanggan',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 8),
            if (asset != null)
              ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: Image.asset(
                  asset,
                  fit: BoxFit.contain,
                  // Aset panduan hilang: tampilkan teks panduan,
                  // bukan ikon error bawaan Flutter.
                  errorBuilder: (_, _, _) => Text(_panduanTeks),
                ),
              )
            else
              Text(_panduanTeks),
          ],
        ),
      ),
    );
  }

  String get _panduanTeks => mitra
      ? 'Terima pesanan maks 15 menit, chat pelanggan '
            'sebelum berangkat, foto sebelum dan sesudah '
            'kerja, harga sesuai kesepakatan aplikasi. '
            'Garansi 7 hari — kerjaan kurang beres? '
            'Diperbaiki gratis.'
      : 'Pilih mitra, isi alamat dan jadwal, chat '
            'mitra di aplikasi. Bayar tunai setelah '
            'selesai atau QRIS. Harga sudah termasuk '
            'peralatan dan bahan standar. Garansi 7 '
            'hari — kerjaan kurang beres? Diperbaiki '
            'gratis.';
}
