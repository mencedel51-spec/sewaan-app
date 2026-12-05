// SEWAAN — Akses Supabase dari klien (SATU tempat inisialisasi).
// Klien HANYA memakai anon key + JWT pengguna. Service role key TIDAK
// PERNAH ada di aplikasi (Phase 1 §8 / Zero Budget).
import 'package:supabase_flutter/supabase_flutter.dart';

class SewaanSupabase {
  static SupabaseClient get client => Supabase.instance.client;

  static User? get currentUser => client.auth.currentUser;

  static String? get userId => currentUser?.id;

  /// Peran aktif pengguna (dari tabel public.users, dicerminkan di
  /// app_metadata oleh Edge Function admin-set-role).
  static Future<String?> currentRole() async {
    final id = userId;
    if (id == null) return null;
    final row = await client.from('users').select('role').eq('id', id).maybeSingle();
    return row?['role'] as String?;
  }
}
