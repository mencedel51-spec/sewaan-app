// SEWAAN -- Pengaturan Tampilan (Admin Dashboard).
// Admin mengubah teks banner Beranda, teks tombol, pengumuman, dan gambar banner tanpa bangun APK baru.
// Perubahan tersimpan di cloud (tabel display_settings, bucket banner_images) dan tampil di Beranda pelanggan dan mitra setelah dibuka ulang/refresh.
// BATAS: warna dasar dan logo utama tetap dari kode dan TIDAK diubah di sini.
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';

import '../../app/theme.dart';
import '../../data/models/display_settings.dart';
import '../../data/repositories/display_settings_repository.dart';
import '../../widgets/home_display_banner.dart';
import 'admin_guard.dart';

class AdminDisplaySettingsPage extends ConsumerStatefulWidget {
  const AdminDisplaySettingsPage({super.key});

  @override
  ConsumerState<AdminDisplaySettingsPage> createState() =>
      _AdminDisplaySettingsPageState();
}

class _AdminDisplaySettingsPageState
    extends ConsumerState<AdminDisplaySettingsPage> {
  final _repo = DisplaySettingsRepository();
  final _titleController = TextEditingController();
  final _buttonController = TextEditingController();
  final _announcementController = TextEditingController();

  DisplaySettings? _current;
  XFile? _pickedImage;
  bool _removeImage = false;
  bool _loading = true;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final settings = await _repo.fetchFresh();
    if (!mounted) return;
    setState(() {
      _current = settings;
      _titleController.text = settings.bannerTitle;
      _buttonController.text = settings.bannerButtonLabel;
      _announcementController.text = settings.announcement ?? '';
      _loading = false;
    });
  }

  DisplaySettings _draft() {
    final title = _titleController.text.trim();
    final button = _buttonController.text.trim();
    final announcement = _announcementController.text.trim();
    return DisplaySettings(
      bannerTitle: title.isEmpty ? DisplaySettings.defaults.bannerTitle : title,
      bannerButtonLabel: button.isEmpty
          ? DisplaySettings.defaults.bannerButtonLabel
          : button,
      announcement: announcement.isEmpty ? null : announcement,
      bannerImageUrl: _removeImage ? null : _current?.bannerImageUrl,
    );
  }

  Future<void> _pickImage() async {
    final picker = ImagePicker();
    final picked = await picker.pickImage(
      source: ImageSource.gallery,
      maxWidth: 1600,
      imageQuality: 85,
    );
    if (picked == null) return;
    setState(() {
      _pickedImage = picked;
      _removeImage = false;
    });
  }

  Future<void> _save() async {
    final title = _titleController.text.trim();
    final button = _buttonController.text.trim();
    if (title.isEmpty || button.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Tulisan banner dan teks tombol tidak boleh kosong.'),
        ),
      );
      return;
    }
    setState(() => _saving = true);
    var imageUrl = _removeImage ? null : _current?.bannerImageUrl;
    if (_pickedImage != null) {
      final upload = await _repo.uploadBannerImage(_pickedImage!);
      if (upload.isFail) {
        if (!mounted) return;
        setState(() => _saving = false);
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(upload.message ?? 'Gagal mengunggah gambar banner.')));
        return;
      }
      imageUrl = upload.value;
    }
    final settings = DisplaySettings(
      bannerTitle: title,
      bannerButtonLabel: button,
      announcement: _announcementController.text.trim().isEmpty
          ? null
          : _announcementController.text.trim(),
      bannerImageUrl: imageUrl,
    );
    final result = await _repo.save(settings);
    if (!mounted) return;
    setState(() => _saving = false);
    if (result.isOk) {
      setState(() {
        _current = settings;
        _pickedImage = null;
        _removeImage = false;
      });
    }
    final message = result.isOk
        ? 'Pengaturan tampilan disimpan. Beranda pelanggan dan mitra menampilkan yang baru setelah dibuka ulang.'
        : result.message ?? 'Gagal menyimpan pengaturan tampilan.';
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  void dispose() {
    _titleController.dispose();
    _buttonController.dispose();
    _announcementController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!isAdminRole(ref)) {
      return AdminDeniedPage(title: 'Pengaturan Tampilan');
    }
    return Scaffold(
      appBar: AppBar(title: const Text('Pengaturan Tampilan')),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                Card(
                  color: const Color(0xFFE8F5EE),
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Text(
                      'Warna dasar dan logo utama tetap dari kode dan tidak diubah di sini. Yang bisa diubah: tulisan banner, teks tombol, pengumuman, dan gambar banner.',
                      style: TextStyle(color: SewaanColors.onLight),
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                TextField(
                  controller: _titleController,
                  decoration: const InputDecoration(
                    labelText: 'Tulisan banner Beranda',
                  ),
                  onChanged: (_) => setState(() {}),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _buttonController,
                  decoration: const InputDecoration(
                    labelText: 'Teks tombol banner',
                  ),
                  onChanged: (_) => setState(() {}),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _announcementController,
                  maxLines: 3,
                  decoration: const InputDecoration(
                    labelText: 'Pengumuman Beranda (kosong = tidak tampil)',
                  ),
                  onChanged: (_) => setState(() {}),
                ),
                const SizedBox(height: 20),
                Text(
                  'Gambar banner',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 8),
                if (_pickedImage != null)
                  ClipRRect(
                    borderRadius: BorderRadius.circular(12),
                    child: Image.file(
                      File(_pickedImage!.path),
                      height: 140,
                      width: double.infinity,
                      fit: BoxFit.cover,
                    ),
                  )
                else if (_current?.bannerImageUrl != null && !_removeImage)
                  ClipRRect(
                    borderRadius: BorderRadius.circular(12),
                    child: Image.network(
                      _current!.bannerImageUrl!,
                      height: 140,
                      width: double.infinity,
                      fit: BoxFit.cover,
                      errorBuilder: (context, error, stackTrace) =>
                          const SizedBox.shrink(),
                    ),
                  )
                else
                  ClipRRect(
                    borderRadius: BorderRadius.circular(12),
                    child: Image.asset(
                      'assets/banner/banner-5-ikon-sewan.jpg',
                      height: 140,
                      width: double.infinity,
                      fit: BoxFit.cover,
                    ),
                  ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    FilledButton.icon(
                      onPressed: _pickImage,
                      icon: const Icon(Icons.photo_library_outlined),
                      label: const Text('Pilih gambar'),
                    ),
                    const SizedBox(width: 8),
                    OutlinedButton.icon(
                      onPressed:
                          (_pickedImage == null &&
                              (_current?.bannerImageUrl == null ||
                                  _removeImage))
                          ? null
                          : () => setState(() {
                              _pickedImage = null;
                              _removeImage = true;
                            }),
                      icon: const Icon(Icons.delete_outline),
                      label: const Text('Hapus gambar'),
                    ),
                  ],
                ),
                const SizedBox(height: 20),
                Text(
                  'Pratinjau',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 8),
                HomeDisplayBanner(settings: _draft(), onButtonPressed: () {}),
                if (_draft().hasAnnouncement) ...[
                  const SizedBox(height: 8),
                  AnnouncementBar(text: _draft().announcement!),
                ],
                const SizedBox(height: 20),
                FilledButton(
                  onPressed: _saving ? null : _save,
                  child: Text(_saving ? 'Menyimpan...' : 'Simpan'),
                ),
              ],
            ),
    );
  }
}
