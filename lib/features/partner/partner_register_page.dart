// SEWAAN MITRA - Partner registration (pendaftaran mitra).
//
// The signed-in user creates their partner_profiles row with
// verification_status 'pending'. KTP upload happens next, on the
// Verification page. Nothing here approves the partner: approval is an
// admin action (admin approval screen still needed, out of scope).

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../core/result.dart';
import '../../data/repositories/partner_repository.dart';

import 'package:latlong2/latlong.dart';

import '../maps/service_location_picker.dart';

class PartnerRegisterPage extends StatefulWidget {
  const PartnerRegisterPage({super.key});

  @override
  State<PartnerRegisterPage> createState() => _PartnerRegisterPageState();
}

class _PartnerRegisterPageState extends State<PartnerRegisterPage> {
  final _repo = PartnerRepository();
  final _name = TextEditingController();
  final _bio = TextEditingController();
  LatLng? _servicePoint;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    _bio.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_name.text.trim().isEmpty) {
      setState(() => _error = 'Isi nama tampilan mitra Anda.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    final existing = await _repo.myProfile();
    if (existing is Ok<Map<String, dynamic>?> && existing.value != null) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Anda sudah terdaftar sebagai mitra.')),
      );
      context.go('/partner');
      return;
    }
    final r = await _repo.createProfile(
      displayName: _name.text.trim(),
      bio: _bio.text.trim(),
      baseLat: _servicePoint?.latitude,
      baseLng: _servicePoint?.longitude,
    );
    if (!mounted) return;
    setState(() => _busy = false);
    if (r is Fail<String>) {
      setState(() => _error = r.message);
      return;
    }
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Pendaftaran terkirim. Status: menunggu verifikasi.'),
      ),
    );
    context.push('/partner/verifikasi');
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Daftar jadi Mitra')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          const Text(
            'Setelah mendaftar, pasang foto profil wajah asli Anda '
            'di Profil Mitra supaya pelanggan mengenali Anda '
            '(dianjurkan, tidak menghalangi pendaftaran).',
          ),
          const SizedBox(height: 12),
          const Text(
            'Daftar sebagai mitra SEWAAN MITRA. Setelah mendaftar, '
            'unggah KTP di halaman Verifikasi. Status Anda "menunggu '
            'verifikasi" sampai admin menyetujuinya.',
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _name,
            decoration: const InputDecoration(
              labelText: 'Nama tampilan mitra',
              hintText: 'contoh: Tukang Bersih Andi',
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _bio,
            maxLines: 3,
            decoration: const InputDecoration(
              labelText: 'Tentang Anda (opsional)',
              hintText: 'Pengalaman dan layanan yang Anda tawarkan',
            ),
          ),
          const SizedBox(height: 16),
          ServiceLocationPicker(
            onChanged: (point) => setState(() => _servicePoint = point),
          ),
          if (_error != null) ...[
            const SizedBox(height: 12),
            Text(
              _error!,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          ],
          const SizedBox(height: 16),
          FilledButton(
            onPressed: _busy ? null : _submit,
            child: _busy
                ? const SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Text('Daftar jadi Mitra'),
          ),
        ],
      ),
    );
  }
}
