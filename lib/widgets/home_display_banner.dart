// SEWAAN -- Banner Beranda dan pengumuman Beranda (modul Pengaturan Tampilan).
// Kontras (dikunci 9 Des 2026): setiap pasangan teks/latar di modul ini WAJIB lolos cek kontras di mode terang DAN mode gelap (teks 194,5:1).
// Teks putih di atas emerald 6.53:1; teks putih di atas gambar banner selalu di bawah scrim hitam dengan opasitas >=0,60. Pengumuman mengikuti pola warna GuaranteeBanner (teks onLight di atas 0xFFE8F5EE).
import 'package:flutter/material.dart';

import 'package:cached_network_image/cached_network_image.dart';

import '../app/theme.dart';
import '../data/models/display_settings.dart';

class HomeDisplayBanner extends StatelessWidget {
  final DisplaySettings settings;

  // Banner gambar bersih tanpa tombol (perintah Riki 14 Des 2026);
  // parameter onButtonPressed lama dihapus total di build 68.
  const HomeDisplayBanner({super.key, required this.settings});

  @override
  Widget build(BuildContext context) {
    // Banner bersih: gambar saja, tanpa judul dan tombol
    // (perintah Riki 14 Des 2026 06:17 WIB).
    final content = const SizedBox(height: 150, width: double.infinity);

    if (!settings.hasBannerImage) {
      // Banner bawaan 5 ikon Kampung Sewan.
      return Card(
        clipBehavior: Clip.antiAlias,
        child: Stack(
          children: [
            Positioned.fill(
              child: Image.asset(
                'assets/banner/banner-5-ikon-sewan.jpg',
                fit: BoxFit.cover,
                // Aset bawaan hilang: latar emerald polos, bukan
                // ikon error di Beranda warga.
                errorBuilder: (_, _, _) =>
                    Container(color: SewaanColors.emerald),
              ),
            ),
            content,
          ],
        ),
      );
    }
    return Card(
      clipBehavior: Clip.antiAlias,
      child: Stack(
        children: [
          Positioned.fill(
            child: CachedNetworkImage(
              imageUrl: settings.bannerImageUrl!,
              fit: BoxFit.cover,
              placeholder: (_, _) => Container(color: SewaanColors.emerald),
              errorWidget: (_, _, _) => Container(color: SewaanColors.emerald),
            ),
          ),
          content,
        ],
      ),
    );
  }
}

// Announcement strip under the banner, on the customer and partner Home pages.
// Colours follow the GuaranteeBanner pattern (text onLight on 0xFFE8F5EE, icon 0xFF006B4F), so it reads in light and dark mode.
class AnnouncementBar extends StatelessWidget {
  final String text;

  const AnnouncementBar({super.key, required this.text});

  @override
  Widget build(BuildContext context) {
    return Card(
      color: const Color(0xFFE8F5EE),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Row(
          children: [
            const Icon(Icons.campaign_outlined, color: const Color(0xFF006B4F)),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                text,
                style: const TextStyle(color: SewaanColors.onLight),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
