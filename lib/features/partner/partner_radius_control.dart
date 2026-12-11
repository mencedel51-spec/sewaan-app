// SEWAAN — Kontrol "Radius Layanan" di Profil Mitra (Phase 34).
//
// Mitra mengatur jarak maksimal orderan yang mau diterima, dari
// rumahnya. "Tanpa batas" berarti menerima orderan dari mana saja
// (perilaku lama). Pilihan 1–10 km.

import 'package:flutter/material.dart';

import '../../core/partner_radius.dart';

/// Dropdown pilihan radius. [value] null = tanpa batas.
class PartnerRadiusControl extends StatelessWidget {
  const PartnerRadiusControl({
    required this.value,
    required this.onChanged,
    super.key,
  });

  final double? value;
  final ValueChanged<double?> onChanged;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Radius Layanan',
          style: Theme.of(context).textTheme.titleMedium,
        ),
        const SizedBox(height: 4),
        const Text(
          'Jarak maksimal orderan yang mau kamu terima dari rumahmu. '
          'Pelanggan di luar radius ini tidak akan melihat penawaranmu.',
        ),
        const SizedBox(height: 8),
        DropdownButtonFormField<double?>(
          value: value,
          decoration: const InputDecoration(
            labelText: 'Radius layanan',
            border: OutlineInputBorder(),
          ),
          items: [
            for (final option in partnerRadiusOptions)
              DropdownMenuItem<double?>(
                value: option,
                child: Text(partnerRadiusLabel(option)),
              ),
          ],
          onChanged: (selected) {
            if (selected != value) onChanged(selected);
          },
        ),
      ],
    );
  }
}
