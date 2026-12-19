// Layar persetujuan mitra MINIMAL (Admin Dashboard).
// Menampilkan mitra yang menunggu verifikasi dan membiarkan admin
// menyetujui / menolaknya. Aturan verifikasi TIDAK diubah: mitra tetap
// 'pending' sampai admin menyetujui di sini. Perubahan status hanya
// boleh dilakukan admin (RLS partner_profiles + trigger
// guard_partner_profile_fields); akun non-admin akan mendapat error
// dari Supabase yang ditampilkan sebagai pesan ramah di bawah.
import '../../widgets/partner_avatar.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'admin_guard.dart';

import 'dart:typed_data';

import '../../core/supabase_client.dart';

// Statistik kinerja satu mitra, dibaca dari tabel bookings, reviews dan
// complaints yang sudah ada (tidak ada tabel baru).
// Ambang kelayakan voucher pilot: min 20 pesanan selesai, rating rata-rata
// >= 4,5, dan nol keluhan belum selesai. Pencatatan penerima voucher tetap
// manual; aplikasi hanya menandai kelayakannya.
class PartnerStats {
  const PartnerStats({
    required this.completedOrders,
    required this.reviewCount,
    required this.ratingSum,
    required this.complaintsTotal,
    required this.complaintsOpen,
  });

  const PartnerStats.empty()
    : completedOrders = 0,
      reviewCount = 0,
      ratingSum = 0,
      complaintsTotal = 0,
      complaintsOpen = 0;

  final int completedOrders;
  final int reviewCount;
  final int ratingSum;
  final int complaintsTotal;
  final int complaintsOpen;

  double? get avgRating => reviewCount == 0 ? null : ratingSum / reviewCount;

  bool get eligible =>
      completedOrders >= 20 && (avgRating ?? 0) >= 4.5 && complaintsOpen == 0;

  List<String> get shortfalls {
    final reasons = <String>[];
    if (completedOrders < 20) {
      reasons.add('kurang ${20 - completedOrders} pesanan selesai');
    }
    final avg = avgRating;
    if (avg == null) {
      reasons.add('belum ada rating');
    } else if (avg < 4.5) {
      reasons.add('rating ${avg.toStringAsFixed(1)} < 4,5');
    }
    if (complaintsOpen > 0) {
      reasons.add('$complaintsOpen keluhan belum selesai');
    }
    return reasons;
  }
}

class PartnerApprovalPage extends ConsumerStatefulWidget {
  const PartnerApprovalPage({super.key});

  @override
  ConsumerState<PartnerApprovalPage> createState() =>
      _PartnerApprovalPageState();
}

class _PartnerApprovalPageState extends ConsumerState<PartnerApprovalPage> {
  static const _labels = <String, String>{
    'pending': 'Menunggu',
    'verified': 'Disetujui',
    'rejected': 'Ditolak',
  };
  String _status = 'pending';
  Future<List<Map<String, dynamic>>>? _future;
  Future<Map<String, PartnerStats>>? _statsFuture;
  String? _busyId;

  @override
  void initState() {
    super.initState();
    _reload();
  }

  void _reload() {
    setState(() {
      _future = SewaanSupabase.client
          .from('partner_profiles')
          .select(
            'id, user_id, display_name, bio, verification_status, '
            'verification_note, created_at, '
            'users!partner_profiles_user_id_fkey(avatar_url, phone)',
          )
          .eq('verification_status', _status)
          .order('created_at', ascending: true)
          .then((rows) => (rows as List).cast<Map<String, dynamic>>());
      _statsFuture = _loadStats();
    });
  }

  // Statistik mitra dari bookings/reviews/complaints (tidak ada tabel baru).
  // Keluhan dihubungkan ke mitra lewat bookings (complaints.booking_id).
  Future<Map<String, PartnerStats>> _loadStats() async {
    final client = SewaanSupabase.client;
    final bookingRows = await client
        .from('bookings')
        .select('id, partner_id, status');
    List<dynamic> reviewRows;
    try { reviewRows = await client.from('reviews').select('partner_id, rating'); } catch (_) { reviewRows = []; }
    List<dynamic> complaintRows;
    try { complaintRows = await client.from('complaints').select('booking_id, status'); } catch (_) { complaintRows = []; }
    final bookingPartner = <String, String>{};
    final completed = <String, int>{};
    for (final row in bookingRows as List) {
      final map = row as Map<String, dynamic>;
      final id = map['id'] as String?;
      final partnerId = map['partner_id'] as String?;
      if (id == null || partnerId == null) continue;
      bookingPartner[id] = partnerId;
      if (map['status'] == 'completed') {
        completed[partnerId] = (completed[partnerId] ?? 0) + 1;
      }
    }
    final reviewCount = <String, int>{};
    final ratingSum = <String, int>{};
    for (final row in reviewRows as List) {
      final map = row as Map<String, dynamic>;
      final partnerId = map['partner_id'] as String?;
      final rating = map['rating'] as num?;
      if (partnerId == null || rating == null) continue;
      reviewCount[partnerId] = (reviewCount[partnerId] ?? 0) + 1;
      ratingSum[partnerId] = (ratingSum[partnerId] ?? 0) + rating.toInt();
    }
    final complaintsTotal = <String, int>{};
    final complaintsOpen = <String, int>{};
    for (final row in complaintRows as List) {
      final map = row as Map<String, dynamic>;
      final partnerId = bookingPartner[map['booking_id'] as String?];
      if (partnerId == null) continue;
      complaintsTotal[partnerId] = (complaintsTotal[partnerId] ?? 0) + 1;
      final status = map['status'] as String?;
      if (status == 'open' || status == 'in_review') {
        complaintsOpen[partnerId] = (complaintsOpen[partnerId] ?? 0) + 1;
      }
    }
    final ids = {
      ...completed.keys,
      ...reviewCount.keys,
      ...complaintsTotal.keys,
    };
    return {
      for (final id in ids)
        id: PartnerStats(
          completedOrders: completed[id] ?? 0,
          reviewCount: reviewCount[id] ?? 0,
          ratingSum: ratingSum[id] ?? 0,
          complaintsTotal: complaintsTotal[id] ?? 0,
          complaintsOpen: complaintsOpen[id] ?? 0,
        ),
    };
  }

  // Bagian 'Statistik Mitra' di bawah kartu mitra.
  Widget _statsSection(String partnerId) {
    return FutureBuilder<Map<String, PartnerStats>>(
      future: _statsFuture,
      builder: (context, snap) {
        if (snap.connectionState == ConnectionState.waiting) {
          return const Padding(
            padding: EdgeInsets.fromLTRB(16, 0, 16, 12),
            child: Text(
              'Memuat statistik mitra...',
              style: TextStyle(color: Colors.grey),
            ),
          );
        }
        if (snap.hasError) {
          return const Padding(
            padding: EdgeInsets.fromLTRB(16, 0, 16, 12),
            child: Text(
              'Statistik mitra gagal dimuat.',
              style: TextStyle(color: Colors.grey),
            ),
          );
        }
        final stats = snap.data?[partnerId] ?? const PartnerStats.empty();
        final avg = stats.avgRating;
        return Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Divider(),
              Wrap(
                spacing: 8,
                runSpacing: 4,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  const Text(
                    'Statistik Mitra',
                    style: TextStyle(fontWeight: FontWeight.bold),
                  ),
                  Chip(
                    label: Text(
                      stats.eligible
                          ? 'Layak voucher pilot'
                          : 'Belum layak voucher pilot',
                      style: const TextStyle(color: Color(0xFF172A35)),
                    ),
                    backgroundColor: stats.eligible
                        ? Colors.green.shade100
                        : Colors.grey.shade200,
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Text('Pesanan selesai: ${stats.completedOrders}'),
              Text(
                avg == null
                    ? 'Rating rata-rata: belum ada ulasan'
                    : 'Rating rata-rata: ${avg.toStringAsFixed(1)} (dari ${stats.reviewCount} ulasan)',
              ),
              Text(
                'Keluhan: ${stats.complaintsTotal} (${stats.complaintsOpen} belum selesai)',
              ),
              if (!stats.eligible)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(
                    'Belum layak: ${stats.shortfalls.join(' • ')}.',
                    style: const TextStyle(color: Colors.grey),
                  ),
                ),
              const Padding(
                padding: EdgeInsets.only(top: 4),
                child: Text(
                  'Ambang pilot voucher: min 20 pesanan selesai, rating >= 4,5, nol keluhan belum selesai. Pencatatan penerima voucher tetap manual.',
                  style: TextStyle(color: Colors.grey, fontSize: 12),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Future<void> _setStatus(
    Map<String, dynamic> profile,
    String status, [
    String? note,
  ]) async {
    final id = profile['id'] as String;
    setState(() => _busyId = id);
    try {
      final adminId = SewaanSupabase.client.auth.currentUser?.id;
      await SewaanSupabase.client
          .from('partner_profiles')
          .update({
            'verification_status': status,
            'verification_note': status == 'rejected' ? (note ?? '') : null,
            'verified_at': status == 'verified'
                ? DateTime.now().toIso8601String()
                : null,
            'verified_by': adminId,
          })
          .eq('id', id);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            status == 'verified'
                ? 'Mitra ${profile['display_name']} disetujui.'
                : 'Mitra ${profile['display_name']} ditolak.',
          ),
        ),
      );
      _reload();
    } catch (e) {
      debugPrint('Verifikasi mitra gagal: $e');
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Gagal memperbarui verifikasi. Pastikan Anda masuk '
            'sebagai admin, lalu coba lagi.',
          ),
        ),
      );
    } finally {
      if (mounted) setState(() => _busyId = null);
    }
  }

  Future<void> _askApprove(Map<String, dynamic> profile) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Setujui mitra?'),
        content: Text(
          'Mitra "${profile['display_name']}" akan diverifikasi dan '
          'bisa menerima pesanan.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Batal'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Setujui'),
          ),
        ],
      ),
    );
    if (ok == true) await _setStatus(profile, 'verified');
  }

  Future<void> _askReject(Map<String, dynamic> profile) async {
    final noteCtrl = TextEditingController();
    final result = await showDialog<String?>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Tolak mitra?'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Mitra "${profile['display_name']}" akan ditolak.'),
            const SizedBox(height: 12),
            TextField(
              controller: noteCtrl,
              decoration: const InputDecoration(
                labelText: 'Alasan penolakan (opsional)',
                border: OutlineInputBorder(),
              ),
              maxLines: 2,
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Batal'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, noteCtrl.text.trim()),
            child: const Text('Tolak'),
          ),
        ],
      ),
    );
    if (result != null) await _setStatus(profile, 'rejected', result);
  }

  String _date(String? iso) {
    if (iso == null || iso.isEmpty) return '';
    final d = DateTime.tryParse(iso);
    if (d == null) return '';
    return '${d.day}/${d.month}/${d.year}';
  }

  @override
  Widget build(BuildContext context) {
    final future = _future;
    // Page-level admin gate behind the router redirect; the approve/reject update itself is enforced server-side by RLS + the guard_partner_profile_fields() trigger.
    if (!isAdminRole(ref)) {
      return const AdminDeniedPage(title: 'Verifikasi Mitra');
    }
    return Scaffold(
      appBar: AppBar(title: const Text('Verifikasi Mitra')),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Mitra baru berstatus menunggu verifikasi sampai '
                  'disetujui admin di sini. Mitra yang disetujui bisa '
                  'menerima pesanan.',
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  initialValue: _status,
                  decoration: const InputDecoration(
                    labelText: 'Status',
                    border: OutlineInputBorder(),
                  ),
                  items: _labels.entries
                      .map(
                        (e) => DropdownMenuItem<String>(
                          value: e.key,
                          child: Text(e.value),
                        ),
                      )
                      .toList(),
                  onChanged: (value) {
                    if (value == null) return;
                    _status = value;
                    _reload();
                  },
                ),
              ],
            ),
          ),
          Expanded(
            child: future == null
                ? const Center(child: CircularProgressIndicator())
                : FutureBuilder<List<Map<String, dynamic>>>(
                    future: future,
                    builder: (context, snapshot) {
                      if (snapshot.connectionState == ConnectionState.waiting) {
                        return const Center(child: CircularProgressIndicator());
                      }
                      if (snapshot.hasError) {
                        return const Center(
                          child: Padding(
                            padding: const EdgeInsets.all(24),
                            child: Text(
                              'Gagal memuat daftar mitra. Periksa koneksi '
                              'dan hak akses admin Anda.',
                              textAlign: TextAlign.center,
                            ),
                          ),
                        );
                      }
                      final items = snapshot.data ?? const [];
                      if (items.isEmpty) {
                        return Center(
                          child: Text(
                            'Tidak ada mitra berstatus '
                            '${_labels[_status] ?? _status}.',
                          ),
                        );
                      }
                      return RefreshIndicator(
                        onRefresh: () async => _reload(),
                        child: ListView.builder(
                          itemCount: items.length,
                          itemBuilder: (context, index) {
                            final item = items[index];
                            final id = item['id'] as String? ?? '';
                            final busy = _busyId == id;
                            final userId = item['user_id'] as String? ?? '';
                            final note = item['verification_note'] as String?;
                            final bio = item['bio'] as String? ?? '';
                            return Card(
                              margin: const EdgeInsets.symmetric(
                                horizontal: 16,
                                vertical: 6,
                              ),
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  ListTile(
                                    leading: PartnerAvatar(
                                      name:
                                          item['display_name']
                                              as String? ??
                                          '-',
                                      avatarPath:
                                          (item['users'] as Map?)?['avatar_url']
                                              as String?,
                                    ),
                                    title: Text(
                                      item['display_name'] as String? ?? '-',
                                    ),
                                    subtitle: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          'Daftar ${_date(item['created_at'] as String?)}'
                                          ' \u2022 ID ${userId.length > 8 ? userId.substring(0, 8) : userId}',
                                        ),
                                        Text(
                                          'HP/WA: '
                                          '${(item['users'] as Map?)?['phone'] ?? 'belum diisi'}',
                                        ),
                                        if (bio.isNotEmpty)
                                          Text(
                                            bio,
                                            maxLines: 2,
                                            overflow: TextOverflow.ellipsis,
                                          ),
                                        if (note != null && note.isNotEmpty)
                                          Text('Catatan: $note'),
                                      ],
                                    ),
                                    trailing: _status == 'pending'
                                        ? (busy
                                              ? const SizedBox(
                                                  width: 24,
                                                  height: 24,
                                                  child:
                                                      CircularProgressIndicator(
                                                        strokeWidth: 2,
                                                      ),
                                                )
                                              : Row(
                                                  mainAxisSize:
                                                      MainAxisSize.min,
                                                  children: [
                                                    IconButton(
                                                      icon: const Icon(
                                                        Icons.check,
                                                        color: Colors.green,
                                                      ),
                                                      tooltip: 'Setujui',
                                                      onPressed: () =>
                                                          _askApprove(item),
                                                    ),
                                                    IconButton(
                                                      icon: const Icon(
                                                        Icons.close,
                                                        color: Colors.red,
                                                      ),
                                                      tooltip: 'Tolak',
                                                      onPressed: () =>
                                                          _askReject(item),
                                                    ),
                                                  ],
                                                ))
                                        : Chip(
                                            label: Text(
                                              _labels[_status] ?? _status,
                                            ),
                                          ),
                                  ),
                                  Padding(
                                    padding: const EdgeInsets.fromLTRB(
                                      16, 0, 16, 8,
                                    ),
                                    child: OutlinedButton.icon(
                                      icon: const Icon(Icons.chat),
                                      label: const Text(
                                        'Kirim Pesan ke Mitra Ini',
                                      ),
                                      onPressed: () => _messagePartner(
                                        context,
                                        userId,
                                        item['display_name']
                                                as String? ??
                                            'Mitra',
                                      ),
                                    ),
                                  ),
                                  _docsSection(id),
                                  _statsSection(id),
                                ],
                              ),
                            );
                          },
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}


/// Dokumen KTP + selfie KTP mitra untuk admin (bucket privat
/// partner_docs, tautan bertanda tangan 10 menit). Tanpa akses
/// publik.
extension _DocsSection on _PartnerApprovalPageState {
  Widget _docsSection(String partnerId) {
    return FutureBuilder<List<Map<String, dynamic>>>(
      future: () async {
        final rows = await SewaanSupabase.client
            .from('partner_documents')
            .select('doc_type, storage_path, status')
            .eq('partner_id', partnerId);
        return List<Map<String, dynamic>>.from(rows as List);
      }(),
      builder: (context, snap) {
        if (snap.connectionState == ConnectionState.waiting) {
          return const Padding(
            padding: EdgeInsets.fromLTRB(16, 0, 16, 12),
            child: Text('Memuat dokumen KTP...'),
          );
        }
        final rows = snap.data ?? [];
        if (rows.isEmpty) {
          return const Padding(
            padding: EdgeInsets.fromLTRB(16, 0, 16, 12),
            child: Text(
              'Dokumen KTP: belum diunggah mitra.',
              style: TextStyle(fontWeight: FontWeight.w600),
            ),
          );
        }
        return Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Dokumen Verifikasi',
                style: TextStyle(fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 8),
              if (!rows.any((r) => r['doc_type'] == 'selfie_ktp'))
                const Padding(
                  padding: EdgeInsets.only(bottom: 8),
                  child: Text(
                    'Selfie dengan KTP: belum diunggah mitra.',
                  ),
                ),
              Wrap(
                spacing: 12,
                runSpacing: 12,
                children: [
                  for (final doc in rows)
                    _DocImage(
                      label: doc['doc_type'] == 'ktp'
                          ? 'KTP'
                          : 'Selfie dengan KTP',
                      storagePath:
                          (doc['storage_path'] as String? ?? '')
                              .replaceFirst('partner_docs/', ''),
                    ),
                ],
              ),
            ],
          ),
        );
      },
    );
  }
}

class _DocImage extends StatelessWidget {
  const _DocImage({required this.label, required this.storagePath});
  final String label;
  final String storagePath;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 160,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: const TextStyle(fontWeight: FontWeight.w600)),
          const SizedBox(height: 4),
          FutureBuilder<Uint8List>(
            future: SewaanSupabase.client.storage
                .from('partner_docs')
                .download(storagePath),
            builder: (context, snap) {
              if (snap.connectionState == ConnectionState.waiting) {
                return const SizedBox(
                  height: 100,
                  child: Center(child: CircularProgressIndicator()),
                );
              }
              if (snap.hasError || snap.data == null) {
                return Text(
                  'Gambar belum bisa dibuka sebagai admin. '
                  'Pastikan masuk dengan akun admin, lalu tarik '
                  'untuk muat ulang. (${snap.error ?? ''})',
                );
              }
              return ClipRRect(
                borderRadius: BorderRadius.circular(8),
                child: Image.memory(
                  snap.data!,
                  height: 110,
                  width: 160,
                  fit: BoxFit.cover,
                ),
              );
            },
          ),
        ],
      ),
    );
  }
}


Future<void> _messagePartner(
  BuildContext context,
  String partnerUserId,
  String name,
) async {
  final controller = TextEditingController();
  final body = await showDialog<String>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text('Pesan ke $name'),
      content: TextField(
        controller: controller,
        maxLines: 4,
        decoration: const InputDecoration(
          hintText: 'Tulis pesan admin untuk mitra ini...',
          border: OutlineInputBorder(),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(ctx).pop(),
          child: const Text('Batal'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(ctx).pop(controller.text.trim()),
          child: const Text('Kirim'),
        ),
      ],
    ),
  );
  if (body == null || body.isEmpty || !context.mounted) return;
  try {
    final db = SewaanSupabase.client;
    var conv = await db
        .from('conversations')
        .select('id')
        .eq('kind', 'support_partner')
        .eq('partner_id', partnerUserId)
        .maybeSingle();
    if (conv == null) {
      try {
        conv = await db
            .from('conversations')
            .insert({
              'kind': 'support_partner',
              'customer_id': partnerUserId,
              'partner_id': partnerUserId,
            })
            .select('id')
            .single();
      } catch (_) {
        conv = await db
            .from('conversations')
            .select('id')
            .eq('kind', 'support_partner')
            .eq('partner_id', partnerUserId)
            .single();
      }
    }
    await db.from('chat_messages').insert({
      'conversation_id': conv['id'],
      'sender_id': SewaanSupabase.userId,
      'sender_role': 'admin',
      'body': body,
    });
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('Pesan terkirim ke $name.')),
    );
  } catch (_) {
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Pesan gagal terkirim. Coba lagi sebentar lagi.'),
      ),
    );
  }
}
