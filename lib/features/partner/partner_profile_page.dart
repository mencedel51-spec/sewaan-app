// SEWAAN MITRA - Partner profile.
//
// View and edit the partner's own partner_profiles row (display name,
// bio, online status). Phone number is not stored on partner_profiles:
// Pelanggan menghubungi mitra lewat chat in-app (0009_chat.sql); nomor WhatsApp tidak ditampilkan di aplikasi.
// profile (users.phone) - it is shown here read-only when available,
// and is never invented.

import 'package:flutter/material.dart';

import '../../core/result.dart';
import '../../core/supabase_client.dart';
import '../../core/validators.dart';
import '../../core/errors.dart';
import '../../data/repositories/partner_repository.dart';
import 'accept_gate_check.dart';
import '../../widgets/partner_avatar.dart';
import '../customer/gender_sections.dart';
import 'partner_gallery_section.dart';
import 'partner_photo_section.dart';
import 'partner_radius_control.dart';
import 'payout_account_section.dart';

class PartnerProfilePage extends StatefulWidget {
  const PartnerProfilePage({super.key});

  @override
  State<PartnerProfilePage> createState() => _PartnerProfilePageState();
}

class _PartnerProfilePageState extends State<PartnerProfilePage> {
  final _repo = PartnerRepository();
  late Future<Result<Map<String, dynamic>?>> _profile;
  final _name = TextEditingController();
  final _bio = TextEditingController();

  /// Phase 34 (Radius Layanan): null = tanpa batas. Diisi dari profil
  /// saat pertama dimuat; sebelum migrasi 0030 kolom belum ada ->
  /// null -> "Tanpa batas".
  double? _radius;
  bool _loaded = false;
  bool _savingProfile = false;
  String? _avatarPath;

  @override
  void initState() {
    super.initState();
    _profile = _repo.myProfile();
  }

  @override
  void dispose() {
    _name.dispose();
    _bio.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Profil Mitra')),
      body: FutureBuilder<Result<Map<String, dynamic>?>>(
        future: _profile,
        builder: (context, snap) {
          if (snap.connectionState == ConnectionState.waiting) {
            return const Center(child: CircularProgressIndicator());
          }
          final result = snap.data;
          if (result is Fail<Map<String, dynamic>?>) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      'Profil belum bisa dimuat. ${result.message}',
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 12),
                    FilledButton(
                      onPressed: () =>
                          setState(() => _profile = _repo.myProfile()),
                      child: const Text('Coba lagi'),
                    ),
                  ],
                ),
              ),
            );
          }
          final profile = (result as Ok<Map<String, dynamic>?>?)?.value;
          if (profile == null) {
            return const Center(
              child: Padding(
                padding: EdgeInsets.all(24),
                child: Text('Anda belum terdaftar sebagai mitra.'),
              ),
            );
          }
          if (!_loaded) {
            _loaded = true;
            _name.text = (profile['display_name'] as String?) ?? '';
            _bio.text = (profile['bio'] as String?) ?? '';
            _radius = (profile['max_service_radius_km'] as num?)?.toDouble();
          }
          final status =
              (profile['verification_status'] as String?) ?? 'pending';
          final rating = (profile['rating_avg'] as num?)?.toDouble();
          final jobs = (profile['total_jobs'] as num?)?.toInt() ?? 0;
          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Card(
                child: ListTile(
                  leading: PartnerAvatar(
                    name: (profile['display_name'] as String?) ?? 'Mitra',
                    avatarPath: _avatarPath,
                    radius: 24,
                  ),
                  title: Text((profile['display_name'] as String?) ?? '-'),
                  subtitle: Text(
                    'Status: ${verificationStatusLabel(status)}  -  '
                    '${rating == null ? 'Rating belum ada' : 'Rating ${rating.toStringAsFixed(1)}'}'
                    '  -  $jobs pekerjaan',
                  ),
                ),
              ),
              const SizedBox(height: 12),
              PartnerPhotoSection(
                displayName: (profile['display_name'] as String?) ?? 'Mitra',
                onAvatarChanged: (path) {
                  if (mounted && _avatarPath != path) {
                    setState(() => _avatarPath = path);
                  }
                },
              ),
              const SizedBox(height: 12),
              _PhoneInlineSection(),
              const SizedBox(height: 12),
              PayoutAccountSection(partnerProfileId: profile['id'] as String),
              const SizedBox(height: 12),
              TextField(
                controller: _name,
                decoration: const InputDecoration(labelText: 'Nama tampilan'),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _bio,
                maxLines: 3,
                decoration: const InputDecoration(labelText: 'Bio'),
              ),
              const SizedBox(height: 12),
              // Phase 34: Radius Layanan — jarak maksimal orderan yang
              // mau diterima mitra.
              PartnerRadiusControl(
                value: _radius,
                onChanged: (selected) {
                  setState(() {
                    _radius = selected;
                  });
                },
              ),
              const SizedBox(height: 12),
              // Pencocokan Urut/Pijit otomatis (21 Des 2026):
              // mitra cukup mengisi jenis kelaminnya sendiri,
              // sistem yang mempertemukan dengan pelanggan
              // berjenis kelamin sama.
              const MyGenderSection(),
              const SizedBox(height: 12),
              // Galeri Hasil Kerja (15 Des 2026): foto kerja nyata
              // yang dilihat pelanggan di Detail Mitra.
              PartnerGallerySection(
                partnerProfileId: profile['id'] as String,
                initialUrls:
                    (profile['gallery_urls'] as List?)
                        ?.map((e) => e.toString())
                        .toList() ??
                    const [],
              ),
              const SizedBox(height: 12),
              FilledButton(
                onPressed: _savingProfile
                    ? null
                    : () async {
                        if (_name.text.trim().isEmpty) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(
                              content: Text(
                                'Nama tampilan tidak boleh kosong.',
                              ),
                            ),
                          );
                          return;
                        }
                        setState(() => _savingProfile = true);
                        final r = await _repo.updateProfile(
                          profile['id'] as String,
                          {
                            'display_name': _name.text.trim(),
                            'bio': _bio.text.trim().isEmpty
                                ? null
                                : _bio.text.trim(),
                            'max_service_radius_km': _radius,
                          },
                        );
                        if (!mounted) return;
                        setState(() => _savingProfile = false);
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text(
                              r is Fail<void>
                                  ? r.message
                                  : 'Profil disimpan.',
                            ),
                          ),
                        );
                      },
                child: Text(
                  _savingProfile ? 'Menyimpan...' : 'Simpan profil',
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}


class _PhoneInlineSection extends StatefulWidget {
  @override
  State<_PhoneInlineSection> createState() => _PhoneInlineSectionState();
}

class _PhoneInlineSectionState extends State<_PhoneInlineSection> {
  final _ctrl = TextEditingController();
  bool _loaded = false;
  bool _loadFailed = false;
  bool _saving = false;
  bool _showPhone = false;
  String? _msg;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final row = await SewaanSupabase.client
          .from('users')
          .select('phone')
          .eq('id', SewaanSupabase.userId ?? '')
          .maybeSingle();
      if (!mounted) return;
      setState(() {
        _ctrl.text = (row?['phone'] as String?) ?? '';
        _loaded = true;
        _loadFailed = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loaded = false;
        _loadFailed = true;
        _msg =
            'Nomor HP belum bisa dimuat. '
            '${SewaanErrorMessages.from(e)}';
      });
    }
  }

  Future<void> _save() async {
    if (_saving) return;
    // Validasi + normalisasi 08... -> +62... sebelum simpan.
    final normalized = normalizeIndonesianPhone(_ctrl.text.trim());
    if (normalized == null) {
      setState(
        () => _msg =
            'Tulis nomor HP yang benar, contoh: 081234567890.',
      );
      return;
    }
    setState(() {
      _saving = true;
      _msg = null;
    });
    try {
      final saved = await SewaanSupabase.client
          .from('users')
          .update({'phone': normalized})
          .eq('id', SewaanSupabase.userId ?? '')
          .select('phone')
          .maybeSingle();
      if (!mounted) return;
      setState(() {
        _saving = false;
        if (saved != null) _ctrl.text = saved['phone'] as String;
        _msg = saved == null
            ? 'Nomor HP belum tersimpan. Coba lagi.'
            : 'Nomor HP tersimpan: '
                  '${SewaanValidators.maskPhone(saved['phone'] as String?)}';
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _msg =
            'Gagal menyimpan nomor HP. '
            '${SewaanErrorMessages.from(e)}';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextField(
          controller: _ctrl,
          keyboardType: TextInputType.phone,
          obscureText: !_showPhone,
          decoration: InputDecoration(
            labelText: 'Nomor HP/WhatsApp',
            hintText: '08xxxxxxxxxx',
            helperText:
                'Nomor disembunyikan. Hanya admin yang dapat melihatnya; '
                'pelanggan menghubungi lewat chat aplikasi.',
            border: const OutlineInputBorder(),
            suffixIcon: IconButton(
              tooltip: _showPhone ? 'Sembunyikan nomor' : 'Lihat nomor',
              icon: Icon(
                _showPhone ? Icons.visibility_off : Icons.visibility,
              ),
              onPressed: () => setState(() => _showPhone = !_showPhone),
            ),
          ),
        ),
        const SizedBox(height: 8),
        if (_loadFailed)
          OutlinedButton.icon(
            onPressed: _load,
            icon: const Icon(Icons.refresh),
            label: const Text('Muat ulang nomor HP'),
          )
        else
          FilledButton.icon(
            onPressed: (_loaded && !_saving) ? _save : null,
            icon: const Icon(Icons.phone_android),
            label: Text(
              _saving ? 'Menyimpan...' : 'Simpan Nomor HP/WhatsApp',
            ),
          ),
        if (_msg != null)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(_msg!),
          ),
      ],
    );
  }
}
