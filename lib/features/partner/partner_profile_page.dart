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
import '../../data/repositories/partner_repository.dart';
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
  String _acceptedGender = 'all';
  bool _loaded = false;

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
            return Center(child: Text(result.message));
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
            _acceptedGender =
                profile['accepted_customer_gender'] as String? ?? 'all';
          }
          final status =
              (profile['verification_status'] as String?) ?? 'pending';
          final rating = (profile['rating_avg'] as num?)?.toDouble() ?? 0;
          final jobs = (profile['total_jobs'] as num?)?.toInt() ?? 0;
          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Card(
                child: ListTile(
                  leading: const Icon(Icons.person),
                  title: Text((profile['display_name'] as String?) ?? '-'),
                  subtitle: Text(
                    'Status: $status  -  Rating ${rating.toStringAsFixed(1)}'
                    '  -  $jobs pekerjaan',
                  ),
                ),
              ),
              const SizedBox(height: 12),
              PartnerPhotoSection(
                displayName: (profile['display_name'] as String?) ?? 'Mitra',
              ),
              const SizedBox(height: 12),
              FilledButton.icon(
                onPressed: () async {
                  final existing = await SewaanSupabase.client.from('users').select('phone').eq('id', SewaanSupabase.userId ?? '').maybeSingle();
                  final controller = TextEditingController(text: (existing?['phone'] as String?) ?? '');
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
                          onPressed: () => Navigator.of(ctx).pop(),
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
                  final saved = await SewaanSupabase.client
                      .from('users')
                      .update({'phone': value})
                      .eq('id', SewaanSupabase.userId ?? '')
                      .select('phone')
                      .maybeSingle();
                  if (saved == null) {
                    if (!context.mounted) return;
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(content: Text('Gagal menyimpan nomor HP. Coba lagi.')),
                    );
                    return;
                  }
                  if (!context.mounted) return;
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text('Nomor HP tersimpan.'),
                    ),
                  );
                },
                icon: const Icon(Icons.phone_android),
                label: const Text('Isi / Ubah Nomor HP/WhatsApp'),
              ),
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
              AcceptedGenderControl(
                value: _acceptedGender,
                onChanged: (selected) {
                  setState(() {
                    _acceptedGender = selected;
                  });
                },
              ),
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
                onPressed: () async {
                  final r = await _repo.updateProfile(profile['id'] as String, {
                    'display_name': _name.text.trim(),
                    'bio': _bio.text.trim().isEmpty ? null : _bio.text.trim(),
                    'max_service_radius_km': _radius,
                    'accepted_customer_gender': _acceptedGender,
                  });
                  if (!context.mounted) return;
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text(
                        r is Fail<void> ? r.message : 'Profil disimpan.',
                      ),
                    ),
                  );
                },
                child: const Text('Simpan profil'),
              ),
            ],
          );
        },
      ),
    );
  }
}
