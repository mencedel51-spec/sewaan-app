// SEWAAN — Akses Supabase dari klien (SATU tempat inisialisasi).
// Klien HANYA memakai anon key + JWT pengguna. Service role key TIDAK
// PERNAH ada di aplikasi (Phase 1 §8 / Zero Budget).
import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class SewaanSupabase {
  static SupabaseClient get client => Supabase.instance.client;

  static User? get currentUser => client.auth.currentUser;

  static String? get userId => currentUser?.id;

  /// Memastikan ada baris di public.users untuk pengguna Auth saat ini.
  ///
  /// Baris ini wajib ada sebelum menulis ke tabel yang merujuk users
  /// (partner_profiles, bookings, reviews, complaints): tanpa baris ini
  /// insert gagal dengan foreign key 23503. Pengguna yang mendaftar saat
  /// tabel users belum ada di cloud tidak punya baris ini, jadi dipastikan
  /// ulang di sini -- saat masuk dan sebelum setiap insert yang merujuk
  /// users. Tidak pernah melempar: kegagalan (tabel belum ada / RLS /
  /// offline) hanya dicatat lewat debugPrint dan dilaporkan sebagai false,
  /// supaya masuk tetap berhasil dan pemanggil bisa menampilkan pesan
  /// yang mudah dipahami.
  static Future<bool> ensureUserProfile() async {
    final user = client.auth.currentUser;
    if (user == null) return false;
    try {
      final existing = await client
          .from('users')
          .select('id')
          .eq('id', user.id)
          .maybeSingle();
      if (existing != null) return true;
    } catch (e) {
      // Lanjut ke insert: select bisa gagal karena RLS, bukan karena
      // barisnya tidak ada.
      debugPrint('ensureUserProfile: pemeriksaan profil gagal: $e');
    }
    try {
      final metadata = user.userMetadata ?? <String, dynamic>{};
    // Peran di tabel users SELALU 'customer'. Peran mitra/admin hidup di
    // partner_profiles / app metadata, bukan di sini. Mengirim role lain
    // (mis. 'partner' dari appMetadata) ditolak RLS users_insert_own dan
    // trigger guard_users_insert (role harus 'customer', is_active true).
    // full_name wajib NOT NULL: pakai metadata bila terisi, bila kosong
    // pakai bagian lokal email, terakhir 'Pengguna'.
    final rawName =
        (metadata['full_name'] as String?) ??
        (metadata['name'] as String?);
    final trimmedName = (rawName ?? '').trim();
    final emailLocal = (user.email ?? '').split('@').first.trim();
    final fullName = trimmedName.isNotEmpty
        ? trimmedName
        : emailLocal.isNotEmpty
            ? emailLocal
            : 'Pengguna';
    // Kolom users.phone punya CHECK phone_format (nomor +62, 8-13 digit
    // setelah +62). Nomor yang tidak cocok harus diabaikan, bukan
    // menggagalkan seluruh insert profil.
    final rawPhone = metadata['phone'];
    final phoneDigits = rawPhone is String ? rawPhone.trim() : '';
    final phone = phoneDigits.startsWith('+62') &&
            phoneDigits.length >= 11 &&
            phoneDigits.length <= 16 &&
            int.tryParse(phoneDigits.substring(3)) != null
        ? phoneDigits
        : null;
    await client.from('users').insert({
      'id': user.id,
      'role': 'customer',
      'is_active': true,
      'full_name': fullName,
      if (phone != null) 'phone': phone,
    });
      return true;
    } catch (e) {
      final text = e.toString();
      // Baris sudah ada (balapan dengan proses lain): anggap berhasil.
      if (text.contains('23505') || text.contains('duplicate key')) {
        return true;
      }
      debugPrint('ensureUserProfile gagal: $e');
      return false;
    }
  }

  /// Peran aktif pengguna (dari tabel public.users, dicerminkan di
  /// app_metadata oleh Edge Function admin-set-role).
  static Future<String?> currentRole() async {
    final id = userId;
    if (id == null) return null;
    // Role yang dicerminkan ke auth metadata (oleh admin-set-role).
    final metaRole = client.auth.currentUser?.appMetadata['role'];
    if (metaRole is String && metaRole.isNotEmpty) return metaRole;
    try {
      final row = await client
          .from('users')
          .select('role')
          .eq('id', id)
          .maybeSingle();
      return row?['role'] as String?;
    } catch (_) {
      // Tabel public.users belum ada di Supabase Cloud (0 tabel):
      // peran tidak diketahui, perlakukan sebagai pelanggan biasa.
      return null;
    }
  }
}
