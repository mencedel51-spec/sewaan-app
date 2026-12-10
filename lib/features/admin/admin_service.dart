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

  static Future<void> update(
    String table,
    String id,
    Map<String, dynamic> values,
  ) async {
    await client.from(table).update(values).eq('id', id);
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
  static Future<void> confirmManualPayment(String paymentId) async {
    await client
        .from('payments')
        .update({'status': 'paid', 'paid_at': DateTime.now().toIso8601String()})
        .eq('id', paymentId);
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
