// SEWAAN — Kontrol "Urutkan Mitra" + label jarak (Phase 33).
//
// Tiga pilihan (kuncian 9 Des 08:35 WIB): Termurah / Terdekat /
// Rating Tertinggi. Warna eksplisit supaya kontras lolos di mode
// terang dan gelap: terpilih = teks putih di emerald; tidak terpilih
// = teks charcoal di mint muda (pasangan yang sama dengan kartu Info
// Pelanggan Phase 32).

import 'package:flutter/material.dart';

import '../../app/theme.dart';
import '../../core/partner_sort.dart';

/// Baris chip pilihan urutan. [busy] menonaktifkan semua chip selama
/// jarak sedang dihitung (pemilihan Terdekat menunggu lokasi + RPC).
class PartnerSortControl extends StatelessWidget {
  const PartnerSortControl({
    required this.sort,
    required this.onChanged,
    this.busy = false,
    super.key,
  });

  final PartnerSort sort;
  final ValueChanged<PartnerSort> onChanged;
  final bool busy;

  IconData _icon(PartnerSort option) => switch (option) {
        PartnerSort.cheapest => Icons.payments_outlined,
        PartnerSort.nearest => Icons.near_me_outlined,
        PartnerSort.topRated => Icons.star_outline,
      };

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        for (final option in PartnerSort.values)
          ChoiceChip(
            label: Text(option.label),
            avatar: Icon(
              _icon(option),
              size: 18,
              color: sort == option ? Colors.white : SewaanColors.onLight,
            ),
            selected: sort == option,
            onSelected: busy ? null : (_) => onChanged(option),
            selectedColor: SewaanColors.emerald,
            backgroundColor: SewaanColors.mintLight,
            labelStyle: TextStyle(
              color: sort == option ? Colors.white : SewaanColors.onLight,
              fontWeight: FontWeight.w700,
            ),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(20),
              side: BorderSide(
                color: sort == option
                    ? SewaanColors.emerald
                    : SewaanColors.mint,
              ),
            ),
          ),
      ],
    );
  }
}

/// Label jarak mitra dari pelanggan, dipakai di kartu penawaran saat
/// urutan Terdekat aktif. Warna mengikuti tema (onSurfaceVariant)
/// supaya kontras lolos di mode terang dan gelap.
class PartnerDistanceLabel extends StatelessWidget {
  const PartnerDistanceLabel({required this.distanceKm, super.key});

  final double distanceKm;

  @override
  Widget build(BuildContext context) {
    return Text(
      '${formatDistanceKm(distanceKm)} dari kamu (perkiraan)',
      style: Theme.of(context).textTheme.bodySmall?.copyWith(
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          ),
    );
  }
}
