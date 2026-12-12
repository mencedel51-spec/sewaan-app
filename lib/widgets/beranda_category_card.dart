import 'package:flutter/material.dart';

/// Kartu kategori di Beranda pelanggan (Phase 30).
///
/// Satu widget untuk kartu "Sewa Kontrakan" dan kartu kategori dari
/// database — keduanya dulu ditulis terpisah dengan layout yang sama.
///
/// Masalah yang diperbaiki (laporan Riki 11 Des 04:34 WIB, screenshot
/// Beranda mode gelap): nama dan deskripsi kategori TERPOTONG —
/// "Sewa Kebutuhan Ha…" dan "Belanja harian, antar jemput, d…".
/// Penyebab: judul 17px + deskripsi 16px hanya muat 2 baris di kartu
/// selebar ~130px, sementara nama terpanjang 24 karakter ("Sewa
/// Teknisi & Perbaikan") dan deskripsi terpanjang 58 karakter.
/// Perbaikan:
///  - Judul 14px (tetap semibold) — nama terpanjang muat 2 baris.
///    (15px masih memotong "Sewa Kebutuhan Harian" di font DejaVu
///    yang lebar; 14px muat dengan aman.)
///  - Deskripsi 14px, maks 4 baris — deskripsi terpanjang muat penuh.
///    Dibungkus Flexible supaya font sistem yang sangat besar tidak
///    membuat Column overflow — deskripsi mengalah, judul tetap utuh.
///  - Jeda 4px antara judul dan deskripsi (dulu menempel).
/// Kartu di grid dibuat lebih tinggi (childAspectRatio 0.72 di
/// Beranda) supaya ada ruang napas bila font sistem diperbesar.
/// Nama tetap memakai label "Sewa …" yang dikunci.
class BerandaCategoryCard extends StatelessWidget {
  const BerandaCategoryCard({
    super.key,
    required this.icon,
    required this.title,
    required this.description,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String description;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              CircleAvatar(
                radius: 20,
                backgroundColor: const Color(0xFF006B4F),
                child: Icon(icon, size: 26, color: Colors.white),
              ),
              const SizedBox(height: 8),
              Text(
                title,
                maxLines: 4,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(
                  context,
                ).textTheme.titleMedium?.copyWith(fontSize: 14),
              ),
              const SizedBox(height: 4),
              // Flexible: bila font sistem diperbesar, deskripsi
              // mengalah (terpotong rapi) daripada Column overflow
              // dan merusak layout. Di skala normal semuanya muat.
              Flexible(
                child: Text(
                  description,
                  maxLines: 4,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    fontSize: 13,
                    height: 1.35,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
