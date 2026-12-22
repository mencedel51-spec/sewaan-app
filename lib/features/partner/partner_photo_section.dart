// SEWAAN — Foto profil mitra di Profil Mitra (0045): unggah
// galeri/kamera, ganti, hapus. Bucket avatars + users.avatar_url.
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show FileOptions;

import '../../core/errors.dart';
import '../../core/supabase_client.dart';
import '../../widgets/partner_avatar.dart';

class PartnerPhotoSection extends StatefulWidget {
  const PartnerPhotoSection({
    required this.displayName,
    this.onAvatarChanged,
    super.key,
  });

  final String displayName;
  final ValueChanged<String?>? onAvatarChanged;

  @override
  State<PartnerPhotoSection> createState() => _PartnerPhotoSectionState();
}

class _PartnerPhotoSectionState extends State<PartnerPhotoSection> {
  String? _avatarPath;
  bool _busy = false;
  bool _loaded = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final uid = SewaanSupabase.userId;
    if (uid == null) return;
    try {
      final row = await SewaanSupabase.client
          .from('users')
          .select('avatar_url')
          .eq('id', uid)
          .maybeSingle();
      if (!mounted) return;
      setState(() {
        _avatarPath = row?['avatar_url'] as String?;
        _loaded = true;
        widget.onAvatarChanged?.call(_avatarPath);
      });
    } catch (_) {
      if (mounted) setState(() => _loaded = true);
    }
  }

  Future<void> _pick(ImageSource source) async {
    final picked = await ImagePicker().pickImage(
      source: source,
      maxWidth: 1024,
      imageQuality: 85,
    );
    final uid = SewaanSupabase.userId;
    if (picked == null || uid == null || !mounted) return;
    setState(() => _busy = true);
    final oldPath = _avatarPath;
    try {
      final path = newAvatarPath(uid, DateTime.now());
      await SewaanSupabase.client.storage
          .from('avatars')
          .upload(
            path,
            File(picked.path),
            fileOptions: const FileOptions(upsert: true),
          );
      await SewaanSupabase.client
          .from('users')
          .update({'avatar_url': path})
          .eq('id', uid);
      if (oldPath != null && oldPath != path && !oldPath.startsWith('http')) {
        try {
          await SewaanSupabase.client.storage.from('avatars').remove([
            oldPath,
          ]);
        } catch (_) {
          // Foto baru sudah tersimpan; berkas lama boleh dibersihkan
          // belakangan dan tidak boleh menggagalkan ganti foto.
        }
      }
      if (!mounted) return;
      setState(() => _avatarPath = path);
      widget.onAvatarChanged?.call(path);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Foto profil diperbarui.')),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Gagal mengunggah foto. ${SewaanErrorMessages.from(e)}',
          ),
        ),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _delete() async {
    final uid = SewaanSupabase.userId;
    if (uid == null) return;
    setState(() => _busy = true);
    try {
      await SewaanSupabase.client
          .from('users')
          .update({'avatar_url': null})
          .eq('id', uid);
      if (!mounted) return;
      setState(() => _avatarPath = null);
      widget.onAvatarChanged?.call(null);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Foto profil dihapus.')),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Gagal menghapus foto. ${SewaanErrorMessages.from(e)}',
          ),
        ),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _sheet() {
    showModalBottomSheet<void>(
      context: context,
      builder: (sheetContext) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.photo_library),
              title: const Text('Pilih dari Galeri'),
              onTap: () {
                Navigator.of(sheetContext).pop();
                _pick(ImageSource.gallery);
              },
            ),
            ListTile(
              leading: const Icon(Icons.camera_alt),
              title: const Text('Ambil dari Kamera'),
              onTap: () {
                Navigator.of(sheetContext).pop();
                _pick(ImageSource.camera);
              },
            ),
            if (_avatarPath != null)
              ListTile(
                leading: const Icon(Icons.delete_outline),
                title: const Text('Hapus foto'),
                onTap: () {
                  Navigator.of(sheetContext).pop();
                  _delete();
                },
              ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final missing = _loaded && _avatarPath == null;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                PartnerAvatar(
                  name: widget.displayName,
                  avatarPath: _avatarPath,
                  radius: 32,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Foto profil mitra',
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      const Text(
                        'Foto wajah asli Anda sendiri, supaya '
                        'pelanggan mengenali mitra yang dipilih.',
                      ),
                    ],
                  ),
                ),
              ],
            ),
            if (missing) ...[
              const SizedBox(height: 8),
              Text(
                'Foto profil belum terisi — pelanggan lebih percaya '
                'mitra yang wajahnya terlihat. Yuk pasang sekarang.',
                style: TextStyle(
                  color: Theme.of(context).colorScheme.error,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
            const SizedBox(height: 8),
            OutlinedButton.icon(
              onPressed: _busy ? null : _sheet,
              icon: const Icon(Icons.photo_camera),
              label: Text(
                _avatarPath == null ? 'Pasang foto profil' : 'Ganti foto',
              ),
            ),
          ],
        ),
      ),
    );
  }
}
