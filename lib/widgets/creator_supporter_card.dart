// SEWAAN — Kartu kreator pendukung (Riki 12 Des 15:12 WIB).
// ibas1986 (@indrabastian15), tetangga Riki, sudah setuju dan
// memilih foto ini sendiri. Ketuk membuka TikTok-nya.
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

class CreatorSupporterCard extends StatelessWidget {
  const CreatorSupporterCard({super.key});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Card(
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: () => launchUrl(
          Uri.parse('https://www.tiktok.com/@indrabastian15'),
          mode: LaunchMode.externalApplication,
        ),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            children: [
              const CircleAvatar(
                radius: 28,
                backgroundColor: Color(0xFF006B4F),
                backgroundImage: AssetImage('assets/creator/ibas1986.jpg'),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'ibas1986',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    Text(
                      '@indrabastian15 • Kreator TikTok pendukung SEWAAN',
                      style: TextStyle(color: scheme.onSurfaceVariant),
                    ),
                    const Text(
                      'Terima kasih sudah mendukung SEWAAN dari '
                      'Kampung Sewan untuk warga.',
                    ),
                  ],
                ),
              ),
              Icon(Icons.open_in_new, color: scheme.primary),
            ],
          ),
        ),
      ),
    );
  }
}
