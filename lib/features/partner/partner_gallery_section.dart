// SEWAAN MITRA — Galeri Hasil Kerja (tugas 1 ronde 15 Des 2026).
//
// Mitra mengunggah foto hasil kerja nyata; pelanggan melihatnya di
// Detail Mitra. Foto di bucket publik partner_gallery (migrasi 0063)
// folder pengguna sendiri, URL publik tersimpan di
// partner_profiles.gallery_urls (0062). Mitra hanya mengelola
// fotonya sendiri (policy folder + RLS profil sendiri).
import 'dart:io';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../../app/theme.dart';
import '../../core/errors.dart';
import '../../core/result.dart';
import '../../core/supabase_client.dart';
import '../../data/repositories/partner_repository.dart';
import '../booking/house_photo.dart';

const partnerGalleryBucket = 'partner_gallery';
const partnerGalleryMax = 12;

/// Path Storage galeri: `<uid>/<timestampMs>.<ext>` (murni, teruji).
String galleryPhotoPath({
  required String userId,
  required int timestampMs,
  required String ext,
}) => '$userId/$timestampMs.$ext';

class PartnerGallerySection extends StatefulWidget {
  const PartnerGallerySection({
    required this.partnerProfileId,
    required this.initialUrls,
    super.key,
  });

  final String partnerProfileId;
  final List<String> initialUrls;

  @override
  State<PartnerGallerySection> createState() => _PartnerGallerySectionState();
}

class _PartnerGallerySectionState extends State<PartnerGallerySection> {
  final _repo = PartnerRepository();
  late List<String> _urls = [...widget.initialUrls];
  bool _busy = false;

  Future<void> _save(List<String> urls) async {
    final r = await _repo.updateProfile(widget.partnerProfileId, {
      'gallery_urls': urls,
    });
    if (!mounted) return;
    if (r is Fail<void>) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(r.message)));
      return;
    }
    setState(() => _urls = urls);
  }

  Future<void> _add() async {
    if (_urls.length >= partnerGalleryMax) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Galeri penuh (maksimal $partnerGalleryMax foto).'),
        ),
      );
      return;
    }
    final source = await showModalBottomSheet<ImageSource>(
      context: context,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.photo_library),
              title: const Text('Pilih dari galeri'),
              onTap: () => Navigator.pop(context, ImageSource.gallery),
            ),
            ListTile(
              leading: const Icon(Icons.photo_camera),
              title: const Text('Ambil foto'),
              onTap: () => Navigator.pop(context, ImageSource.camera),
            ),
          ],
        ),
      ),
    );
    if (source == null || !mounted) return;
    final picked = await ImagePicker().pickImage(
      source: source,
      maxWidth: 1280,
      imageQuality: 85,
    );
    if (picked == null || !mounted) return;
    final uid = SewaanSupabase.userId;
    if (uid == null) return;
    setState(() => _busy = true);
    try {
      final path = galleryPhotoPath(
        userId: uid,
        timestampMs: DateTime.now().millisecondsSinceEpoch,
        ext: safeHousePhotoExtension(picked.path),
      );
      await SewaanSupabase.client.storage
          .from(partnerGalleryBucket)
          .upload(path, File(picked.path));
      final url = SewaanSupabase.client.storage
          .from(partnerGalleryBucket)
          .getPublicUrl(path);
      await _save([..._urls, url]);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Foto hasil kerja ditambahkan.')),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(
              SnackBar(
                content: Text(
                  'Foto gagal diunggah. '
                  '${SewaanErrorMessages.from(e)}',
                ),
              ),
            );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _remove(String url) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Hapus foto ini?'),
        content: const Text(
          'Foto tidak lagi tampil di profil Anda untuk pelanggan.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Batal'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Hapus'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    setState(() => _busy = true);
    try {
      // Hapus file dari bucket bila URL-nya milik bucket ini.
      final marker = '/$partnerGalleryBucket/';
      final idx = url.indexOf(marker);
      if (idx >= 0) {
        await SewaanSupabase.client.storage.from(partnerGalleryBucket).remove([
          url.substring(idx + marker.length),
        ]);
      }
    } catch (_) {
      // File gagal dihapus tidak menghalangi penghapusan dari profil.
    }
    await _save(_urls.where((u) => u != url).toList());
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.photo_library, color: SewaanColors.emerald),
                const SizedBox(width: 8),
                Text('Galeri Hasil Kerja', style: theme.textTheme.titleMedium),
              ],
            ),
            const SizedBox(height: 4),
            const Text(
              'Foto hasil kerja nyata Anda. Pelanggan melihatnya di '
              'profil Anda sebelum memesan.',
            ),
            const SizedBox(height: 12),
            if (_urls.isEmpty)
              const Text('Belum ada foto hasil kerja.')
            else
              GridView.builder(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: 3,
                  crossAxisSpacing: 8,
                  mainAxisSpacing: 8,
                ),
                itemCount: _urls.length,
                itemBuilder: (context, i) => Stack(
                  fit: StackFit.expand,
                  children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(12),
                      child: CachedNetworkImage(
                        imageUrl: _urls[i],
                        fit: BoxFit.cover,
                        errorWidget: (_, _, _) =>
                            const Center(child: Icon(Icons.broken_image)),
                      ),
                    ),
                    Positioned(
                      top: 2,
                      right: 2,
                      child: Material(
                        color: SewaanColors.charcoal,
                        shape: const CircleBorder(),
                        child: IconButton(
                          icon: const Icon(
                            Icons.delete,
                            color: Colors.white,
                            size: 18,
                          ),
                          tooltip: 'Hapus foto',
                          onPressed: _busy ? null : () => _remove(_urls[i]),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            const SizedBox(height: 12),
            OutlinedButton.icon(
              onPressed: _busy ? null : _add,
              icon: const Icon(Icons.add_a_photo),
              label: Text(
                _busy
                    ? 'Mengunggah...'
                    : 'Tambah Foto (${_urls.length}/$partnerGalleryMax)',
              ),
            ),
          ],
        ),
      ),
    );
  }
}
