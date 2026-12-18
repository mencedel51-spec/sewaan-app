// SEWAAN — Gerbang bersama sebelum mitra menerima pesanan
// (build 68). Aturan Riki: mitra yang belum mengisi nomor
// HP/WhatsApp atau rekening pencairan TIDAK bisa menerima pesanan.
// Gerbang ini FAIL-CLOSED: bila pemeriksaan gagal (jaringan/izin),
// pesanan TIDAK diterima dan mitra diberi tahu jujur — bukan
// diloloskan diam-diam. Dipakai empat jalan Terima: layar pesanan
// masuk, daftar Pesanan, Detail pesanan, dan aksi notifikasi.
import 'package:flutter/material.dart';

import '../../core/errors.dart';
import '../../core/supabase_client.dart';
import '../../core/validators.dart';

/// Normalisasi nomor HP Indonesia ke format +62… yang diterima
/// database (CHECK phone_format). Mengembalikan null bila tidak
/// valid menurut [SewaanValidators.phone].
String? normalizeIndonesianPhone(String raw) {
  if (SewaanValidators.phone(raw) != null) return null;
  var digits = raw.replaceAll(RegExp(r'[^0-9]'), '');
  if (digits.startsWith('0')) digits = '62${digits.substring(1)}';
  if (!digits.startsWith('62')) return null;
  return '+$digits';
}

/// Label status verifikasi mitra dalam bahasa Indonesia.
String verificationStatusLabel(String? status) => switch (status) {
      'verified' => 'Terverifikasi',
      'rejected' => 'Ditolak',
      'pending' => 'Menunggu verifikasi',
      _ => 'Menunggu verifikasi',
    };

/// Periksa syarat menerima pesanan. Mengembalikan null bila boleh
/// menerima, atau pesan jujur bila belum boleh / pemeriksaan gagal.
/// [partnerId] adalah id partner_profiles mitra ini; bila null,
/// dicari dari pengguna yang masuk. Query rekening SELALU difilter
/// partner_id mitra ini (bukan baris siapa pun).
Future<String?> checkPartnerAcceptGate({String? partnerId}) async {
  try {
    final uid = SewaanSupabase.userId;
    if (uid == null) {
      return 'Anda belum masuk. Masuk dulu, lalu coba lagi.';
    }
    final user = await SewaanSupabase.client
        .from('users')
        .select('phone')
        .eq('id', uid)
        .maybeSingle();
    final phone = ((user?['phone'] as String?) ?? '').trim();
    var pid = partnerId;
    if (pid == null || pid.isEmpty) {
      final profile = await SewaanSupabase.client
          .from('partner_profiles')
          .select('id')
          .eq('user_id', uid)
          .maybeSingle();
      pid = profile?['id'] as String?;
    }
    if (pid == null || pid.isEmpty) {
      return 'Profil mitra Anda belum ditemukan. Lengkapi dulu di '
          'Profil Mitra, lalu coba lagi.';
    }
    final payout = await SewaanSupabase.client
        .from('partner_payout_accounts')
        .select('account_number')
        .eq('partner_id', pid)
        .maybeSingle();
    final account = ((payout?['account_number'] as String?) ?? '').trim();
    if (phone.isEmpty || account.isEmpty) {
      final missing = [
        if (phone.isEmpty) 'nomor HP/WhatsApp',
        if (account.isEmpty) 'nomor rekening pencairan',
      ].join(' dan ');
      return 'Belum bisa terima pesanan. Lengkapi dulu $missing di '
          'Profil Mitra, lalu coba lagi.';
    }
    return null;
  } catch (_) {
    // Fail-closed: pemeriksaan gagal = tidak menerima.
    return 'Syarat menerima pesanan belum bisa diperiksa (koneksi '
        'atau izin bermasalah). Pesanan belum diterima. Periksa '
        'internet Anda, lalu coba lagi. Bila terus gagal, lengkapi '
        'nomor HP dan rekening pencairan di Profil Mitra.';
  }
}

/// Minta mitra pengganti setelah pesanan pending ditolak/dibatalkan
/// (RPC reassign_booking, migrasi 0064). Best-effort: mengembalikan
/// kalimat jujur untuk ditampilkan — TIDAK menjanjikan pengganti
/// pasti dapat.
Future<String> reassignAfterReject(String bookingId) async {
  try {
    final next = await SewaanSupabase.client.rpc(
      'reassign_booking',
      params: {'p_booking': bookingId, 'p_reason': 'rejected'},
    );
    if (next == null) {
      return 'Belum ada mitra pengganti yang tersedia saat ini; '
          'pesanan menunggu mitra lain atau admin.';
    }
    return 'Pesanan diteruskan ke mitra pengganti untuk '
        'dikonfirmasi.';
  } catch (_) {
    return 'Mitra pengganti belum bisa dicarikan otomatis; admin '
        'akan membantu mencarikan pengganti.';
  }
}

/// Gerbang nomor HP pelanggan sebelum membuat pesanan (laundry /
/// kontrakan): bila users.phone sudah terisi, langsung lolos. Bila
/// belum, tampilkan dialog isi nomor (normalisasi 08… → +62…,
/// divalidasi) dan simpan. Mengembalikan true hanya bila nomor
/// benar-benar tersimpan/terisi.
Future<bool> ensureCustomerPhone(BuildContext context) async {
  final uid = SewaanSupabase.userId;
  if (uid == null) {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Anda belum masuk. Masuk dulu ya.')),
      );
    }
    return false;
  }
  try {
    final user = await SewaanSupabase.client
        .from('users')
        .select('phone')
        .eq('id', uid)
        .maybeSingle();
    final phone = ((user?['phone'] as String?) ?? '').trim();
    if (phone.isNotEmpty) return true;
  } catch (e) {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Nomor HP Anda belum bisa diperiksa. '
            '${SewaanErrorMessages.from(e)}',
          ),
        ),
      );
    }
    return false;
  }
  if (!context.mounted) return false;
  final controller = TextEditingController();
  String? errorText;
  final saved = await showDialog<bool>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setDialogState) => AlertDialog(
        title: const Text('Isi Nomor HP/WhatsApp'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Nomor HP wajib diisi supaya mitra bisa menghubungi '
              'Anda soal pesanan ini.',
            ),
            const SizedBox(height: 12),
            TextField(
              controller: controller,
              keyboardType: TextInputType.phone,
              decoration: InputDecoration(
                labelText: 'Nomor HP/WhatsApp',
                hintText: '08xxxxxxxxxx',
                errorText: errorText,
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Batal'),
          ),
          FilledButton(
            onPressed: () async {
              final normalized =
                  normalizeIndonesianPhone(controller.text.trim());
              if (normalized == null) {
                setDialogState(() {
                  errorText =
                      'Tulis nomor HP yang benar, contoh: 081234567890.';
                });
                return;
              }
              try {
                await SewaanSupabase.client
                    .from('users')
                    .update({'phone': normalized}).eq('id', uid);
                if (ctx.mounted) Navigator.of(ctx).pop(true);
              } catch (e) {
                setDialogState(() {
                  errorText = SewaanErrorMessages.from(e);
                });
              }
            },
            child: const Text('Simpan'),
          ),
        ],
      ),
    ),
  );
  controller.dispose();
  return saved == true;
}
