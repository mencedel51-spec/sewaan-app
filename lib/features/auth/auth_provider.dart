// SEWAAN — Auth state + service (Phase 4).
//
// Daftar/masuk memakai Supabase Auth saja. Profil di tabel public.users
// dipastikan ada (best-effort) saat sign-in dan sebelum tulis yang merujuk
// users (lihat SewaanSupabase.ensureUserProfile): pengguna yang mendaftar saat
// tabel users belum ada di cloud tidak punya baris profil, dan tanpa baris itu
// insert ke partner_profiles / bookings / reviews / complaints gagal dengan
// foreign key 23503. Kegagalan memastikan profil TIDAK menggagalkan masuk;
// ia dicatat (debugPrint) dan pemanggil menampilkan pesan yang mudah dipahami.
import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/supabase_client.dart';
import '../../core/validators.dart';
import '../../data/models/user_profile.dart';

class AuthState {
  const AuthState({this.isLoggedIn = false, this.role, this.profile});

  final bool isLoggedIn;
  final String? role;
  final UserProfile? profile;
}

/// Loads the public.users profile for [userId], or null when the row (or
/// the whole table) does not exist yet. Auth works without a profile.
Future<UserProfile?> _loadProfile(String userId) async {
  try {
    final row = await SewaanSupabase.client
        .from('users')
        .select()
        .eq('id', userId)
        .maybeSingle();
    if (row == null) return null;
    return UserProfile.fromJson(row);
  } catch (_) {
    // Tabel public.users belum ada di Supabase Cloud (0 tabel) atau
    // RLS menolak baca: lanjutkan hanya dengan user Auth.
    return null;
  }
}

/// Best-effort insert/upsert of the public.users profile row created at
/// sign-up. Silently skipped when the table does not exist yet in the
/// cloud; the Auth user (with full_name/phone in user_metadata) is the
/// source of truth until migrations are pushed.
Future<void> _insertProfileBestEffort({
  required String userId,
  required String fullName,
  String? phone,
}) async {
  try {
    await SewaanSupabase.client.from('users').upsert({
      'id': userId,
      'role': 'customer',
      'full_name': fullName,
      if (phone != null && phone.isNotEmpty) 'phone': phone,
    }, onConflict: 'id');
  } catch (e) {
    // Kegagalan membuat profil TIDAK menggagalkan daftar, tapi dicatat
    // supaya tidak hilang diam-diam: baris users akan dipastikan ulang
    // saat masuk (lihat signIn / _sync).
    debugPrint('Profil users gagal dibuat saat daftar: $e');
  }
}

AuthState _stateFor(User? user, UserProfile? profile) {
  // SATU sumber peran: users.role — sama dengan yang diperiksa
  // server (is_admin()). appMetadata['role'] hanya cadangan bila
  // baris users belum ada (profil belum termuat/terbuat); metadata
  // lama tidak boleh menimpa peran di database, supaya UI dan
  // server tidak berbeda pendapat soal siapa admin.
  final metaRole = user?.appMetadata['role'] as String?;
  return AuthState(
    isLoggedIn: user != null,
    role:
        profile?.role ??
        (metaRole != null && metaRole.isNotEmpty ? metaRole : null),
    profile: profile,
  );
}

/// Notifier yang memegang status auth dan mendengarkan perubahan sesi
/// Supabase. Dipisah dari provider agar tidak ada siklus: provider tidak
/// pernah membaca dirinya sendiri.
class AuthStateNotifier extends StateNotifier<AuthState> {
  AuthStateNotifier() : super(const AuthState()) {
    final client = SewaanSupabase.client;
    final user = client.auth.currentUser;
    state = _stateFor(user, null);
    _subscription = client.auth.onAuthStateChange.listen(
      (data) => unawaited(_sync(data.session?.user)),
    );
    // Sesi tersimpan dipulihkan oleh Supabase; profil dimuat di latar.
    unawaited(_sync(user));
  }

  late final StreamSubscription _subscription;

  Future<void> _sync(User? user) async {
    var profile = user == null ? null : await _loadProfile(user.id);
    if (user != null && profile == null) {
      // Sesi lama / daftar sebelum tabel users ada: buat baris profilnya
      // sekarang (best-effort, tidak menggagalkan masuk), lalu muat ulang.
      await SewaanSupabase.ensureUserProfile();
      profile = await _loadProfile(user.id);
    }
    // Abaikan hasil basi bila pengguna sudah berubah selama pemuatan.
    if (SewaanSupabase.client.auth.currentUser?.id != user?.id) return;
    state = _stateFor(user, profile);
  }

  /// Sets the auth state from AuthService (sign-in / sign-up /
  /// sign-out). The StateNotifier `state` setter is protected, so
  /// external writers go through this method.
  void setAuthState(AuthState value) {
    state = value;
  }

  @override
  void dispose() {
    _subscription.cancel();
    super.dispose();
  }
}

final authStateProvider = StateNotifierProvider<AuthStateNotifier, AuthState>(
  (ref) => AuthStateNotifier(),
);

final authServiceProvider = Provider<AuthService>((ref) => AuthService(ref));

class AuthService {
  AuthService(this.ref);

  final Ref ref;

  Future<void> signIn({required String email, required String password}) async {
    final response = await SewaanSupabase.client.auth.signInWithPassword(
      email: email.trim(),
      password: password,
    );
    final user = response.user ?? SewaanSupabase.client.auth.currentUser;
    if (user == null) {
      throw const AuthException('Masuk gagal: tidak ada sesi yang dibuat.');
    }
    // Baris users bisa hilang bila pengguna mendaftar saat tabel users
    // belum ada di cloud: pastikan ada dulu, lalu muat profilnya.
    await SewaanSupabase.ensureUserProfile();
    final profile = await _loadProfile(user.id);
    ref.read(authStateProvider.notifier).setAuthState(_stateFor(user, profile));
  }

  Future<void> signUp({
    required String fullName,
    required String email,
    required String password,
    String? phone,
  }) async {
    // Nomor HP dinormalisasi 08 -> +62 SEBELUM metadata + upsert:
    // database hanya menerima +62, nomor mentah 08 ditolak
    // constraint dan hilang diam-diam (akar masalah build 54-65).
    final normalizedPhone = SewaanValidators.normalizePhone(phone);
    final response = await SewaanSupabase.client.auth.signUp(
      email: email.trim(),
      password: password,
      data: {
        'full_name': fullName.trim(),
        if (normalizedPhone != null) 'phone': normalizedPhone,
      },
    );
    final user = response.user;
    if (user == null) return;
    // Langkah profil opsional: dilewati bila tabel users belum ada.
    await _insertProfileBestEffort(
      userId: user.id,
      fullName: fullName.trim(),
      phone: normalizedPhone,
    );
    final profile = await _loadProfile(user.id);
    // Bila konfirmasi email aktif, session == null dan pengguna belum
    // masuk: state tetap keluar; halaman daftar menampilkan pesan
    // konfirmasi email. Bila tidak aktif, pengguna langsung masuk.
    if (response.session != null) {
      ref
          .read(authStateProvider.notifier)
          .setAuthState(_stateFor(user, profile));
    }
  }

  Future<void> signOut() async {
    await SewaanSupabase.client.auth.signOut();
    ref.read(authStateProvider.notifier).setAuthState(const AuthState());
  }

  /// Sends the password-reset email. No redirectTo: the app has no deep
  /// link configured, so Supabase uses the dashboard Site URL / email
  /// template link; the user sets a new password in the browser, then
  /// signs in again in the app.
  Future<void> resetPassword({required String email}) async {
    await SewaanSupabase.client.auth.resetPasswordForEmail(email.trim());
  }
}
