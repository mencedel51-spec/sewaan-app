import 'dart:io';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import 'gender_sections.dart';
import 'saved_addresses_page.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/supabase_client.dart';
import '../../core/validators.dart';
import '../../data/models/user_profile.dart';
import '../../widgets/partner_avatar.dart';
import '../auth/auth_provider.dart';

/// Profil pelanggan SEWAAN.
///
/// Menampilkan data pengguna, foto profil, alamat tersimpan,
/// dan tombol Keluar yang jelas. Dompet Saldo asli ada di Beranda.
class CustomerProfilePage extends ConsumerStatefulWidget {
  const CustomerProfilePage({super.key});

  @override
  ConsumerState<CustomerProfilePage> createState() =>
      _CustomerProfilePageState();
}

class _CustomerProfilePageState extends ConsumerState<CustomerProfilePage> {
  UserProfile? _profile;
  bool _loadingProfile = true;
  bool _profileLoadFailed = false;
  bool _uploadingPhoto = false;
  bool _showPhone = false;

  @override
  void initState() {
    super.initState();
    _loadAll();
  }

  Future<void> _loadAll() async {
    UserProfile? profile;
    var failed = false;
    try {
      profile = await _loadProfile();
      // Sudah masuk tetapi baris profil tidak ada = gagal muat,
      // bukan "Pengguna SEWAAN" tanpa penjelasan (S-09).
      if (profile == null &&
          SewaanSupabase.client.auth.currentUser != null) {
        failed = true;
      }
    } catch (_) {
      profile = null;
      failed = true;
    }
    if (!mounted) return;
    setState(() {
      _profile = profile;
      _loadingProfile = false;
      _profileLoadFailed = failed;
    });
  }

  Future<UserProfile?> _loadProfile() async {
    final user = SewaanSupabase.client.auth.currentUser;
    if (user == null) return null;
    final row = await SewaanSupabase.client
        .from('users')
        .select()
        .eq('id', user.id)
        .maybeSingle();
    if (row == null) return null;
    return UserProfile.fromJson(row);
  }

  Future<void> _pickPhoto(ImageSource source) async {
    final picked = await ImagePicker().pickImage(
      source: source,
      maxWidth: 1024,
      imageQuality: 85,
    );
    if (picked == null || !mounted) return;
    final user = SewaanSupabase.client.auth.currentUser;
    if (user == null) return;
    setState(() {
      _uploadingPhoto = true;
    });
    final oldPath = _profile?.avatarUrl;
    try {
      final path = newAvatarPath(user.id, DateTime.now());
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
          .eq('id', user.id);
      if (oldPath != null && oldPath != path && !oldPath.startsWith('http')) {
        try {
          await SewaanSupabase.client.storage.from('avatars').remove([
            oldPath,
          ]);
        } catch (_) {
          // Foto baru sudah tersimpan; jangan gagalkan hanya karena
          // berkas lama belum terhapus.
        }
      }
      final profile = await _loadProfile();
      if (!mounted) return;
      setState(() {
        _profile = profile;
      });
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Foto profil diperbarui.')));
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Foto gagal diunggah. Periksa internet Anda, lalu coba lagi.',
          ),
        ),
      );
    } finally {
      if (mounted) {
        setState(() {
          _uploadingPhoto = false;
        });
      }
    }
  }

  void _showPhotoSheet() {
    showModalBottomSheet<void>(
      context: context,
      builder: (sheetContext) {
        return SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                leading: const Icon(Icons.photo_library),
                title: const Text('Pilih dari Galeri'),
                onTap: () {
                  Navigator.of(sheetContext).pop();
                  _pickPhoto(ImageSource.gallery);
                },
              ),
              ListTile(
                leading: const Icon(Icons.camera_alt),
                title: const Text('Ambil dari Kamera'),
                onTap: () {
                  Navigator.of(sheetContext).pop();
                  _pickPhoto(ImageSource.camera);
                },
              ),
            ],
          ),
        );
      },
    );
  }

  Future<void> _editPhone() async {
    final value = await showDialog<String>(
      context: context,
      builder: (_) =>
          _PhoneEditDialog(initial: _profile?.phone ?? ''),
    );
    if (value == null || !mounted) return;
    try {
      await SewaanSupabase.client
          .from('users')
          .update({'phone': value})
          .eq('id', SewaanSupabase.userId ?? '');
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Nomor HP belum bisa disimpan. Periksa internet Anda, lalu coba lagi.',
          ),
        ),
      );
      return;
    }
    // Muat ulang profil supaya nomor baru langsung tampil (T-04).
    await _loadAll();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Nomor HP tersimpan.')),
    );
  }

  Future<void> _confirmSignOut() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          title: const Text('Keluar dari SEWAAN?'),
          content: const Text('Anda harus masuk lagi untuk memakai SEWAAN.'),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: const Text('Batal'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: const Text('Keluar'),
            ),
          ],
        );
      },
    );
    if (confirmed != true) return;
    await ref.read(authServiceProvider).signOut();
  }

  @override
  Widget build(BuildContext context) {
    final email = SewaanSupabase.client.auth.currentUser?.email ?? '-';
    final phone = _profile?.phone;
    final avatarPath = _profile?.avatarUrl;
    final avatarUrl = (avatarPath != null && avatarPath.isNotEmpty)
        ? (avatarPath.startsWith('http')
              ? avatarPath
              : SewaanSupabase.client.storage
                    .from('avatars')
                    .getPublicUrl(avatarPath))
        : null;
    return Scaffold(
      appBar: AppBar(title: const Text('Profil')),
      body: _loadingProfile
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                if (_profileLoadFailed) ...[
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'Profil belum bisa dimuat. Periksa internet Anda, lalu coba lagi.',
                          ),
                          const SizedBox(height: 8),
                          FilledButton(
                            onPressed: () {
                              setState(() => _loadingProfile = true);
                              _loadAll();
                            },
                            child: const Text('Coba Lagi'),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                ],
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      children: [
                        Stack(
                          alignment: Alignment.bottomRight,
                          children: [
                            CircleAvatar(
                              radius: 44,
                              backgroundImage: avatarUrl != null
                                  ? NetworkImage(avatarUrl)
                                  : null,
                              child: avatarUrl == null
                                  ? const Icon(Icons.person, size: 44)
                                  : null,
                            ),
                            if (_uploadingPhoto)
                              const Positioned.fill(
                                child: Center(
                                  child: CircularProgressIndicator(),
                                ),
                              ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        Text(
                          _profile?.fullName ?? 'Pengguna SEWAAN',
                          style: Theme.of(context).textTheme.titleLarge,
                        ),
                        const SizedBox(height: 4),
                        Text(email),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Flexible(
                              child: Text(
                                (phone != null && phone.isNotEmpty)
                                    ? 'Nomor HP/WhatsApp: '
                                          '${_showPhone ? phone : SewaanValidators.maskPhone(phone)}'
                                    : 'Nomor HP/WhatsApp belum diisi',
                              ),
                            ),
                            if (phone != null && phone.isNotEmpty)
                              IconButton(
                                tooltip: _showPhone
                                    ? 'Sembunyikan nomor'
                                    : 'Lihat nomor',
                                icon: Icon(
                                  _showPhone
                                      ? Icons.visibility_off
                                      : Icons.visibility,
                                ),
                                onPressed: () => setState(
                                  () => _showPhone = !_showPhone,
                                ),
                              ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        FilledButton.icon(
                          onPressed: _editPhone,
                          icon: const Icon(Icons.phone_android),
                          label: const Text('Isi / Ubah Nomor HP'),
                        ),
                        const SizedBox(height: 12),
                        OutlinedButton.icon(
                          onPressed: _uploadingPhoto ? null : _showPhotoSheet,
                          icon: const Icon(Icons.camera_alt),
                          label: const Text('Ubah Foto Profil'),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                const MyGenderSection(),
                const SizedBox(height: 16),
                Card(
                  child: ListTile(
                    leading: const Icon(Icons.location_on),
                    title: const Text('Alamat Tersimpan'),
                    subtitle: const Text(
                      'Simpan alamat rumah dan pin sekali',
                    ),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () {
                      Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (_) => const SavedAddressesPage(),
                        ),
                      );
                    },
                  ),
                ),
                // Admin entry: rendered ONLY for admins. Customers and ordinary
                // partners never see this tile. Role comes from the users table
                // (_profile) and from AuthProvider (app_metadata, mirrored by the
                // admin-set-role Edge Function). The /admin route is also guarded
                // in the router and by RLS + triggers server-side.
                if (_profile?.isAdmin == true || ref.watch(authStateProvider).role == 'admin')
                  Card(
                    child: ListTile(
                      leading: const Icon(Icons.admin_panel_settings),
                      title: const Text('Admin Dashboard'),
                      subtitle: const Text('Verifikasi Mitra, Kategori, Pesanan'),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () => context.push('/admin'),
                    ),
                  ),
                const SizedBox(height: 24),
                FilledButton.icon(
                  onPressed: _confirmSignOut,
                  icon: const Icon(Icons.logout),
                  label: const Text('Keluar'),
                  style: FilledButton.styleFrom(
                    backgroundColor: Colors.red,
                    minimumSize: const Size(0, 48),
                  ),
                ),
              ],
            ),
    );
  }
}

/// Dialog isi/ubah nomor HP (T-04): normalisasi 08 -> +62 dan
/// validasi pola +62 sebelum dikembalikan. Controller dimiliki
/// dialog ini dan di-dispose bersamanya.
class _PhoneEditDialog extends StatefulWidget {
  const _PhoneEditDialog({required this.initial});

  final String initial;

  @override
  State<_PhoneEditDialog> createState() => _PhoneEditDialogState();
}

class _PhoneEditDialogState extends State<_PhoneEditDialog> {
  late final _controller = TextEditingController(text: widget.initial);
  String? _error;
  bool _showPhone = false;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _save() {
    var value = _controller.text.replaceAll(RegExp(r'[^0-9+]'), '');
    if (value.startsWith('0')) value = '+62${value.substring(1)}';
    if (value.startsWith('62')) value = '+$value';
    if (!RegExp(r'^\+62[0-9]{8,13}$').hasMatch(value)) {
      setState(
        () => _error = 'Nomor belum benar. Contoh: 081234567890.',
      );
      return;
    }
    Navigator.of(context).pop(value);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Nomor HP/WhatsApp'),
      content: TextField(
        controller: _controller,
        keyboardType: TextInputType.phone,
        autofocus: true,
        obscureText: !_showPhone,
        decoration: InputDecoration(
          labelText: 'Nomor HP/WhatsApp',
          hintText: '08xxxxxxxxxx',
          errorText: _error,
          suffixIcon: IconButton(
            tooltip: _showPhone ? 'Sembunyikan nomor' : 'Lihat nomor',
            icon: Icon(
              _showPhone ? Icons.visibility_off : Icons.visibility,
            ),
            onPressed: () => setState(() => _showPhone = !_showPhone),
          ),
        ),
        onSubmitted: (_) => _save(),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Batal'),
        ),
        FilledButton(onPressed: _save, child: const Text('Simpan')),
      ],
    );
  }
}
