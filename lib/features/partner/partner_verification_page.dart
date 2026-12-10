// SEWAAN MITRA - Partner verification (verifikasi mitra).
//
// Partner side only: the partner uploads KTP (and optionally a
// selfie-with-KTP) to the private 'partner_docs' Storage bucket and the
// partner_documents row is created with status 'pending'. The partner
// then waits: verification_status stays 'pending' until an admin
// approves it in the SEWAAN app (Admin Dashboard → "Verifikasi Mitra").
// The partner cannot self-approve.

import 'dart:io';

import 'package:flutter/material.dart';
import '../../app/theme.dart';
import 'package:image_picker/image_picker.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/result.dart';
import '../../core/supabase_client.dart';
import '../../data/repositories/partner_repository.dart';

const Map<String, String> docTypeLabels = {
  'ktp': 'KTP',
  'selfie_ktp': 'Foto selfie dengan KTP',
};

class PartnerVerificationPage extends StatefulWidget {
  const PartnerVerificationPage({super.key});

  @override
  State<PartnerVerificationPage> createState() =>
      _PartnerVerificationPageState();
}

class _PartnerVerificationPageState extends State<PartnerVerificationPage> {
  final _repo = PartnerRepository();
  final _picker = ImagePicker();
  late Future<Result<Map<String, dynamic>?>> _profile;
  Future<Result<List<Map<String, dynamic>>>>? _docs;
  bool _uploading = false;

  @override
  void initState() {
    super.initState();
    _profile = _repo.myProfile();
  }

  void _reload(String partnerId) {
    final docs = _repo.myDocuments(partnerId);
    setState(() {
      _docs = docs;
    });
  }

  Future<void> _upload(String partnerId, String docType) async {
    final picked = await _picker.pickImage(source: ImageSource.gallery);
    if (picked == null || !mounted) return;
    setState(() => _uploading = true);
    try {
      final file = File(picked.path);
      final fileName = docType == 'ktp' ? 'ktp.jpg' : 'selfie_ktp.jpg';
      final storagePath = '$partnerId/$fileName';
      final client = SewaanSupabase.client;
      await client.storage
          .from('partner_docs')
          .upload(
            storagePath,
            file,
            fileOptions: const FileOptions(upsert: true),
          );
      final existing = await client
          .from('partner_documents')
          .select('id')
          .eq('partner_id', partnerId)
          .eq('doc_type', docType)
          .maybeSingle();
      if (existing == null) {
        await client.from('partner_documents').insert({
          'partner_id': partnerId,
          'doc_type': docType,
          'storage_path': 'partner_docs/$storagePath',
          'status': 'pending',
        });
      } else {
        await client
            .from('partner_documents')
            .update({
              'storage_path': 'partner_docs/$storagePath',
              'status': 'pending',
            })
            .eq('id', existing['id']);
      }
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Dokumen diunggah. Status: menunggu verifikasi.'),
        ),
      );
      _reload(partnerId);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Unggah gagal: $e')),
      );
    } finally {
      if (mounted) setState(() => _uploading = false);
    }
  }
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Verifikasi (KTP)')),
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
                child: Text(
                  'Anda belum terdaftar sebagai mitra. Daftar dulu di Beranda Mitra.',
                  textAlign: TextAlign.center,
                ),
              ),
            );
          }
          final partnerId = profile['id'] as String;
          final status = (profile['verification_status'] as String?) ?? 'pending';
          _docs ??= _repo.myDocuments(partnerId);
          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Card(
                color: status == 'verified'
                    ? Colors.green.shade50
                    : Colors.amber.shade50,
                child: ListTile(

                  textColor: SewaanColors.onLight,

                  iconColor: status == 'verified' ? SewaanColors.emerald : SewaanColors.pendingOnLight,

                  leading: Icon(

                    status == 'verified' ? Icons.verified : Icons.hourglass_top,

                  ),
                  title: Text(

                    'Status verifikasi: $status',

                    style: const TextStyle(color: SewaanColors.onLight, fontWeight: FontWeight.w700),

                  ),
                  subtitle: const Text(
                    'Unggah KTP Anda. Status menjadi "menunggu verifikasi" '
        'sampai admin menyetujuinya. Persetujuan dilakukan admin '
        'di aplikasi SEWAAN (Admin Dashboard → "Verifikasi Mitra").',
        style: const TextStyle(color: SewaanColors.onLightSoft),
                  ),
                ),
              ),
              const SizedBox(height: 16),
              Text('Dokumen', style: Theme.of(context).textTheme.titleMedium),
              const SizedBox(height: 8),
              FutureBuilder<Result<List<Map<String, dynamic>>>>(
                future: _docs,
                builder: (context, docSnap) {
                  if (docSnap.connectionState == ConnectionState.waiting) {
                    return const Center(child: CircularProgressIndicator());
                  }
                  final docsResult = docSnap.data;
                  final docs = (docsResult as Ok<List<Map<String, dynamic>>>?)
                          ?.value ??
                      [];
                  final byType = {
                    for (final d in docs) d['doc_type'] as String: d,
                  };
                  return Column(
                    children: [
                      for (final entry in docTypeLabels.entries)
                        Card(
                          child: ListTile(
                            leading: const Icon(Icons.badge),
                            title: Text(entry.value),
                            subtitle: Text(
                              byType.containsKey(entry.key)
                                  ? 'Status: ${byType[entry.key]!['status'] ?? '-'}'
                                      '${byType[entry.key]!['review_note'] != null ? ' - ${byType[entry.key]!['review_note']}' : ''}'
                                  : 'Belum diunggah',
                            ),
                            trailing: _uploading
                                ? const SizedBox(
                                    width: 20,
                                    height: 20,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                    ),
                                  )
                                : FilledButton(
                                    onPressed: () => _upload(partnerId, entry.key),
                                    child: Text(
                                      byType.containsKey(entry.key)
                                          ? 'Unggah ulang'
                                          : 'Unggah',
                                    ),
                                  ),
                          ),
                        ),
                    ],
                  );
                },
              ),
            ],
          );
        },
      ),
    );
  }
}
