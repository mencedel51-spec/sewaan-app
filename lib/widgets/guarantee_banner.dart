import 'package:flutter/material.dart';

import '../app/theme.dart';

/// Janji garansi 7 hari untuk konsumen.
/// Ditampilkan di Beranda, detail layanan, checkout, dan struk.
// Kartu berlatar mint terang EKSPLISIT (#E8F5EE) dan teks memakai
// SewaanColors.onLight/onLightSoft yang juga eksplisit, supaya terbaca
// di mode terang DAN mode gelap (teks tema jadi putih di mode gelap).
//
// Phase 30 (11 Des 2026, perintah Riki 04:34 WIB): kalimat kedua
// ("Lapor lewat Pengaduan dan sertakan foto; admin mengatur perbaikan
// gratisnya.") DIHAPUS — kartu hanya berisi janji garansinya saja.
// Alur lapornya tetap ada lewat tombol Pengaduan di Beranda.
class GuaranteeBanner extends StatelessWidget {
  const GuaranteeBanner({super.key});

  @override
  Widget build(BuildContext context) {
    return const Card(
      color: Color(0xFFE8F5EE),
      child: Padding(
        padding: EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(Icons.verified_user_outlined, color: Color(0xFF006B4F)),
            SizedBox(width: 8),
            Expanded(
              child: Text(
                'Garansi 7 hari \u2014 kerjaan kurang beres? Diperbaiki gratis.',
                style: TextStyle(
                  fontWeight: FontWeight.bold,
                  color: SewaanColors.onLight,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
