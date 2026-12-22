// SEWAAN — Foto profil mitra (0045). Tanpa foto: inisial nama
// dalam lingkaran emerald, bukan gambar kosong/rusak.
import 'package:flutter/material.dart';

import '../core/supabase_client.dart';

/// Path baru setiap ganti foto. Path lama yang sama persis membuat
/// URL publik tidak berubah, sehingga cache gambar HP/CDN tetap
/// menampilkan foto lama walau berkas di server sudah diganti.
String newAvatarPath(String userId, DateTime now) =>
    '$userId/avatar-${now.millisecondsSinceEpoch}.jpg';

String? avatarPublicUrl(String? path) {
  if (path == null || path.isEmpty) return null;
  if (path.startsWith('http')) return path;
  return SewaanSupabase.client.storage.from('avatars').getPublicUrl(path);
}

class PartnerAvatar extends StatefulWidget {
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
  State<PartnerAvatar> createState() => _PartnerAvatarState();
}

class _PartnerAvatarState extends State<PartnerAvatar> {
  bool _imageFailed = false;

  @override
  void didUpdateWidget(PartnerAvatar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.avatarPath != widget.avatarPath) {
      _imageFailed = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final url = _imageFailed ? null : avatarPublicUrl(widget.avatarPath);
    return CircleAvatar(
      radius: widget.radius,
      backgroundColor: const Color(0xFF006B4F),
      foregroundColor: Colors.white,
      backgroundImage: url == null ? null : NetworkImage(url),
      // URL rusak/kosong di server: tampilkan inisial, bukan
      // lingkaran kosong.
      onBackgroundImageError: url == null
          ? null
          : (_, _) {
              if (mounted) setState(() => _imageFailed = true);
            },
      child: url == null
          ? Text(
              widget.name.isNotEmpty ? widget.name[0].toUpperCase() : '?',
              style: TextStyle(
                color: Colors.white,
                fontWeight: FontWeight.bold,
                fontSize: widget.radius * 0.8,
              ),
            )
          : null,
    );
  }
}
