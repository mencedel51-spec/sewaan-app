import 'dart:convert';

import 'package:flutter/material.dart';
import '../../core/supabase_client.dart';

// Shared helpers for Phase 7 admin modules. Role changes go through
// the admin-set-role Edge Function only (never direct UPDATE on users.role).
class AdminApi {
  static get client => SewaanSupabase.client;
  static Future<List<Map<String, dynamic>>> list(
    String table, {
    String order = 'created_at',
    bool ascending = false,
    int limit = 200,
  }) async {
    final res = await client
        .from(table)
        .select()
        .order(order, ascending: ascending)
        .limit(limit);
    return (res as List)
        .map((e) => Map<String, dynamic>.from(e as Map))
        .toList();
  }

  /// Update satu baris. PENTING (Phase 23): PostgREST TIDAK error bila
  /// RLS memblokir update — hasilnya 0 baris, diam-diam. Karena itu
  /// update di sini SELALU memakai .select() dan memeriksa ada baris
  /// yang berubah; 0 baris = gagal, dan pemanggil WAJIB menampilkannya
  /// sebagai gagal (jangan pernah toast sukses palsu).
  static Future<void> update(
    String table,
    String id,
    Map<String, dynamic> values,
  ) async {
    final res = await client
        .from(table)
        .update(values)
        .eq('id', id)
        .select();
    if ((res as List).isEmpty) {
      throw Exception(
        'Perubahan tidak tersimpan — aturan database menolak update ini (0 baris berubah).',
      );
    }
  }

  static Future<Map<String, dynamic>> insert(
    String table,
    Map<String, dynamic> values,
  ) async {
    final res = await client.from(table).insert(values).select().single();
    return Map<String, dynamic>.from(res as Map);
  }

  static Future<void> setUserRole(String userId, String role) async {
    await client.functions.invoke(
      'admin-set-role',
      body: {'user_id': userId, 'role': role},
    );
  }

  // Confirm a manual (bank transfer / e-wallet / QRIS) payment.
  // Cash confirmation is deliberately NOT offered (owner Q-a..Q-d unanswered).
  //
  // Phase 23: JANGAN update langsung — tidak ada kebijakan RLS yang
  // mengizinkan klien mengubah status payments, dan update tanpa
  // .select() gagal diam-diam (toast sukses palsu, 11 Des 02:10 WIB).
  // Keputusan pembayaran kini lewat RPC admin_set_payment_status
  // (migrasi 0027, SECURITY DEFINER, hanya role admin).
  static Future<void> confirmManualPayment(String paymentId) async {
    final res = await client.rpc(
      'admin_set_payment_status',
      params: {
        'p_payment_id': paymentId,
        'p_to_status': 'paid',
        'p_note': 'Dikonfirmasi lunas oleh admin',
      },
    );
    parsePaymentDecision(res, 'Konfirmasi pembayaran');
  }

  /// Tolak pembayaran admin: status -> 'failed' + pesanan dibatalkan
  /// (RPC 0027). Mengembalikan hasil RPC apa adanya supaya halaman
  /// bisa melaporkan dengan jujur apakah pesanan ikut dibatalkan.
  static Future<Map<String, dynamic>> rejectPayment(
    String paymentId, {
    String? note,
  }) async {
    final res = await client.rpc(
      'admin_set_payment_status',
      params: {
        'p_payment_id': paymentId,
        'p_to_status': 'failed',
        'p_note': note ?? 'Pembayaran ditolak oleh admin',
      },
    );
    return parsePaymentDecision(res, 'Penolakan pembayaran');
  }

  static Future<String?> loadSetting(String key) async {
    final res = await client
        .from('platform_settings')
        .select('value')
        .eq('key', key)
        .maybeSingle();
    if (res == null) return null;
    return (res as Map)['value'] as String?;
  }

  static Future<void> saveSetting(String key, String value) async {
    await client.from('platform_settings').upsert({'key': key, 'value': value});
  }

  static Map<String, dynamic> decodeJsonSetting(String? raw) {
    if (raw == null || raw.isEmpty) return {};
    try {
      final v = jsonDecode(raw);
      return v is Map<String, dynamic> ? v : {};
    } catch (_) {
      return {};
    }
  }
}

/// Rencana simpan dialog Pengguna (Phase 24): hanya panggil layanan
/// yang benar-benar berubah.
///
/// Latar: tombol Simpan dulu SELALU memanggil setUserRole (Edge
/// Function admin-set-role) lebih dulu, walau peran tidak berubah.
/// Fungsi itu TIDAK di-deploy (daftar Edge Function cloud kosong),
/// jadi pemanggilan selalu gagal dan update is_active sesudahnya
/// tidak pernah berjalan. Kebijakan RLS users_update_own sendiri
/// SUDAH mengizinkan admin (USING/WITH CHECK: id = auth.uid() OR
/// is_admin(), terverifikasi live di cloud) dan trigger
/// guard_users_role_change mengizinkan admin — jadi TIDAK perlu
/// migrasi; cukup jangan panggil fungsi mati saat tidak dibutuhkan.
({bool updateActive, bool changeRole}) adminUserSavePlan({
  required String initialRole,
  required String role,
  required bool initialActive,
  required bool active,
}) {
  return (
    updateActive: active != initialActive,
    changeRole: role != initialRole,
  );
}

/// Periksa hasil jsonb RPC admin_set_payment_status (migrasi 0027).
/// Fungsi murni (bisa di-test tanpa Supabase): 'ok' harus true,
/// selain itu lempar dengan alasan server. Dipakai confirmManualPayment
/// dan rejectPayment supaya sukses palsu tidak mungkin lagi.
Map<String, dynamic> parsePaymentDecision(dynamic res, String aksi) {
  final map = res is Map ? Map<String, dynamic>.from(res) : <String, dynamic>{};
  if (map['ok'] != true) {
    throw Exception(
      '$aksi gagal: ${map['reason'] ?? 'tidak ada konfirmasi dari server'}',
    );
  }
  return map;
}

String adminStr(Map row, String key) {
  final v = row[key];
  return v == null ? '' : v.toString();
}

num adminNum(Map row, String key) {
  final v = row[key];
  if (v is num) return v;
  return num.tryParse(v?.toString() ?? '') ?? 0;
}

String idr(num? value) {
  if (value == null) return '-';
  final s = value.toInt().toString();
  final buf = StringBuffer();
  for (var i = 0; i < s.length; i++) {
    if (i > 0 && (s.length - i) % 3 == 0) buf.write('.');
    buf.write(s[i]);
  }
  return 'Rp $buf';
}

String adminDate(String? iso) {
  if (iso == null || iso.isEmpty) return '-';
  final d = DateTime.tryParse(iso);
  if (d == null) return iso;
  final l = d.toLocal();
  String two(int n) => n.toString().padLeft(2, '0');
  return '${two(l.day)}/${two(l.month)}/${l.year} ${two(l.hour)}:${two(l.minute)}';
}

void adminSnack(BuildContext context, String message, {bool error = false}) {
  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(
      content: Text(message),
      backgroundColor: error ? Colors.red : null,
    ),
  );
}

Future<bool> adminConfirm(
  BuildContext context,
  String title,
  String body,
) async {
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(title),
      content: Text(body),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(ctx).pop(false),
          child: const Text('Batal'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(ctx).pop(true),
          child: const Text('Ya'),
        ),
      ],
    ),
  );
  return ok ?? false;
}
