// SEWAAN — Widget logo resmi (FINAL, 5 Des 2026).
// Memakai assets/logo/logo-sewaan-final.jpg — JANGAN ubah bentuk S atau
// posisi kepala. Bila file PNG/SVG resmi menyusul, ganti path di sini
// (dan di SewaanConstants.logoAsset) — bukan di tiap halaman.
import 'package:flutter/material.dart';
import '../app/constants.dart';

class SewaanLogo extends StatelessWidget {
  /// [size] = tinggi logo. [showTagline] menampilkan tagline di bawah.
  const SewaanLogo({
    super.key,
    this.size = 120,
    this.showTagline = false,
    this.taglineColor,
  });

  final double size;
  final bool showTagline;
  
  /// Colour of the tagline. Defaults to the theme body text. Pass a dark
  /// colour when the logo sits on a light surface (e.g. the white splash
  /// screen) so it stays readable in dark mode too.
  final Color? taglineColor;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Image.asset(
          SewaanConstants.logoAsset,
          height: size,
          fit: BoxFit.contain,
          errorBuilder: (_, _, _) => Icon(
            Icons.handyman,
            size: size * 0.6,
            color: Theme.of(context).colorScheme.primary,
          ),
        ),
        if (showTagline) ...[
          const SizedBox(height: 8),
          Text(
            SewaanConstants.tagline,
            style: Theme.of(context).textTheme.bodyMedium?.copyWith(
              color: taglineColor ?? Theme.of(context).textTheme.bodyMedium?.color,
            ),
            textAlign: TextAlign.center,
          ),
        ],
      ],
    );
  }
}
