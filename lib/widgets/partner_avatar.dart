// SEWAAN — Foto profil mitra (0045). Tanpa foto: inisial nama
// dalam lingkaran emerald, bukan gambar kosong/rusak.
import 'package:flutter/material.dart';

import '../core/supabase_client.dart';

String? avatarPublicUrl(String? path) {
  if (path == null || path.isEmpty) return null;
  if (path.startsWith('http')) return path;
  return SewaanSupabase.client.storage.from('avatars').getPublicUrl(path);
}

class PartnerAvatar extends StatelessWidget {
  const PartnerAvatar({
    required this.name,
    this.avatarPath,
    this.radius = 24,
    super.key,
  });

  final String name;
  final String? avatarPath;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final url = avatarPublicUrl(avatarPath);
    return CircleAvatar(
      radius: radius,
      backgroundColor: const Color(0xFF006B4F),
      foregroundColor: Colors.white,
      backgroundImage: url == null ? null : NetworkImage(url),
      child: url == null
          ? Text(
              name.isNotEmpty ? name[0].toUpperCase() : '?',
              style: TextStyle(
                color: Colors.white,
                fontWeight: FontWeight.bold,
                fontSize: radius * 0.8,
              ),
            )
          : null,
    );
  }
}
