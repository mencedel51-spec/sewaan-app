import 'dart:io';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import 'gender_sections.dart';
import 'saved_addresses_page.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/supabase_client.dart';
import '../../data/models/user_profile.dart';
import '../auth/auth_provider.dart';

/// Profil pelanggan SEWAAN.
///
/// Menampilkan data pengguna, foto profil, saldo dompet (simulasi),
/// dan tombol Keluar yang jelas.
class CustomerProfilePage extends ConsumerStatefulWidget {
  const CustomerProfilePage({super.key});

  @override
  ConsumerState<CustomerProfilePage> createState() =>
      _CustomerProfilePageState();
}

class _CustomerProfilePageState extends ConsumerState<CustomerProfilePage> {
  UserProfile? _profile;
  bool _loadingProfile = true;
  bool _uploadingPhoto = false;
  int _simBalance = 0;

  String get _userId =>
      SewaanSupabase.client.auth.currentUser?.id ?? 'anonymous';

  String get _balanceKey => 'sim_wallet_balance_$_userId';

  @override
  void initState() {
    super.initState();
    _loadAll();
  }

  Future<void> _loadAll() async {
    UserProfile? profile;
    try {
      profile = await _loadProfile();
    } catch (_) {
      profile = null;
    }
    final prefs = await SharedPreferences.getInstance();
    if (!mounted) return;
    setState(() {
      _profile = profile;
      _loadingProfile = false;
      _simBalance = prefs.getInt(_balanceKey) ?? 0;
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

  String _rp(int value) {
    final s = value.toString();
    final buf = StringBuffer();
    for (var i = 0; i < s.length; i++) {
      if (i > 0 && (s.length - i) % 3 == 0) buf.write('.');
      buf.write(s[i]);
    }
    return 'Rp${buf.toString()}';
  }

  Future<void> _pickPhoto(ImageSource source) async {
    final picked = await ImagePicker().pickImage(
      source: source,
      maxWidth: 1024,
      imageQuality: 85,
    );
    if (picked == null) return;
    final user = SewaanSupabase.client.auth.currentUser;
    if (user == null) return;
    setState(() {
      _uploadingPhoto = true;
    });
    try {
      final path = '${user.id}/avatar.jpg';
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
      final profile = await _loadProfile();
      if (!mounted) return;
      setState(() {
        _profile = profile;
      });
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Foto profil diperbarui.')));
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('Gagal mengunggah foto: $e')));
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

  Future<void> _addSimBalance(int amount) async {
    final prefs = await SharedPreferences.getInstance();
    final next = _simBalance + amount;
    await prefs.setInt(_balanceKey, next);
    if (!mounted) return;
    setState(() {
      _simBalance = next;
    });
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('Saldo simulasi bertambah ${_rp(amount)}.')),
    );
  }

  void _showTopUpDialog() {
    final customController = TextEditingController();
    var selected = 100000;
    showDialog<void>(
      context: context,
      builder: (dialogContext) {
        return StatefulBuilder(
          builder: (dialogContext2, setDialogState) {
            return AlertDialog(
              title: const Text('Isi Saldo (Simulasi)'),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Text(
                    'Pilih nominal. Saldo ini hanya simulasi untuk uji coba, '
                    'tersimpan di perangkat ini, dan bukan uang sungguhan. '
                    'Pembayaran pesanan tetap tunai.',
                  ),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 8,
                    children: [50000, 100000, 200000, 500000].map((amount) {
                      return ChoiceChip(
                        label: Text(_rp(amount)),
                        selected: selected == amount,
                        onSelected: (value) {
                          if (value) {
                            setDialogState(() {
                              selected = amount;
                            });
                          }
                        },
                      );
                    }).toList(),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: customController,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                      labelText: 'Nominal lain (Rp)',
                      hintText: 'cth. 75000',
                    ),
                  ),
                ],
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.of(dialogContext).pop(),
                  child: const Text('Batal'),
                ),
                FilledButton(
                  onPressed: () {
                    final custom = int.tryParse(
                      customController.text
                          .replaceAll('.', '')
                          .replaceAll(',', '')
                          .trim(),
                    );
                    final amount = (custom != null && custom > 0)
                        ? custom
                        : selected;
                    Navigator.of(dialogContext).pop();
                    _addSimBalance(amount);
                  },
                  child: const Text('Isi Saldo'),
                ),
              ],
            );
          },
        );
      },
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
                        Text(
                          (phone != null && phone.isNotEmpty)
                              ? 'Nomor HP/WhatsApp: $phone'
                              : 'Nomor HP/WhatsApp belum diisi',
                        ),
                        const SizedBox(height: 8),
                        FilledButton.icon(
                          onPressed: () async {
                            final controller =
                                TextEditingController(text: phone ?? '');
                            final value = await showDialog<String>(
                              context: context,
                              builder: (ctx) => AlertDialog(
                                title: const Text('Nomor HP/WhatsApp'),
                                content: TextField(
                                  controller: controller,
                                  keyboardType: TextInputType.phone,
                                  decoration: const InputDecoration(
                                    labelText: 'Nomor HP/WhatsApp',
                                    hintText: '08xxxxxxxxxx',
                                  ),
                                ),
                                actions: [
                                  TextButton(
                                    onPressed: () =>
                                        Navigator.of(ctx).pop(),
                                    child: const Text('Batal'),
                                  ),
                                  FilledButton(
                                    onPressed: () => Navigator.of(ctx)
                                        .pop(controller.text.trim()),
                                    child: const Text('Simpan'),
                                  ),
                                ],
                              ),
                            );
                            if (value == null || value.isEmpty) return;
                            var phoneValue = value.replaceAll(RegExp(r'[^0-9+]'), '');
                            if (phoneValue.startsWith('0')) phoneValue = '+62${phoneValue.substring(1)}';
                            if (phoneValue.startsWith('62')) phoneValue = '+$phoneValue';
                            await SewaanSupabase.client
                                .from('users')
                                .update({'phone': phoneValue})
                                .eq('id', SewaanSupabase.userId ?? '');
                            if (!context.mounted) return;
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(
                                content: Text('Nomor HP tersimpan.'),
                              ),
                            );
                            setState(() {});
                          },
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
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Saldo Dompet (Simulasi)',
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                        const SizedBox(height: 8),
                        Text(
                          _rp(_simBalance),
                          style: Theme.of(context).textTheme.headlineMedium,
                        ),
                        const SizedBox(height: 8),
                        const Text(
                          'SIMULASI: bukan uang sungguhan. Saldo ini hanya '
                          'tersimpan di perangkat ini untuk uji coba. '
                          'Pembayaran pesanan tetap tunai.',
                        ),
                        const SizedBox(height: 12),
                        FilledButton.icon(
                          onPressed: _showTopUpDialog,
                          icon: const Icon(Icons.account_balance_wallet),
                          label: const Text('Isi Saldo (Simulasi)'),
                        ),
            const SizedBox(height: 12),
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
                      ],
                    ),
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
