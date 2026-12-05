// SEWAAN — Auth state (Riverpod).
// Logika lengkap (login/daftar/reset/ganti peran) diimplementasikan
// penuh di Phase 4. File ini menyiapkan provider + model state agar
// router dan halaman lain bisa menggunakannya sejak Phase 3.
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/supabase_client.dart';
import '../../data/models/user_profile.dart';

class AuthState {
  final bool isLoggedIn;
  final String? role;
  final UserProfile? profile;
  const AuthState({this.isLoggedIn = false, this.role, this.profile});
}

final authStateProvider = StateProvider<AuthState>((ref) {
  // TODO Phase 4: dengarkan Supabase auth state changes + muat profil
  // dari public.users. Untuk scaffold, state awal = belum masuk.
  return const AuthState();
});

final authServiceProvider = Provider<AuthService>((ref) => AuthService(ref));

class AuthService {
  AuthService(this.ref);
  final Ref ref;

  Future<void> signIn({required String email, required String password}) async {
    // TODO Phase 4: Supabase.instance.client.auth.signInWithPassword,
    // lalu muat profil + simpan fcm_token.
    throw UnimplementedError('Phase 4');
  }

  Future<void> signUp({
    required String fullName,
    required String email,
    required String password,
    String? phone,
  }) async {
    // TODO Phase 4: signUp + INSERT public.users (role=customer) +
    // INSERT customer_profiles. Registrasi publik TIDAK PERNAH membuat admin.
    throw UnimplementedError('Phase 4');
  }

  Future<void> signOut() async {
    await SewaanSupabase.client.auth.signOut();
    ref.read(authStateProvider.notifier).state = const AuthState();
  }

  Future<void> resetPassword(String email) async {
    // TODO Phase 4: resetPasswordForEmail dengan redirect ke aplikasi.
    throw UnimplementedError('Phase 4');
  }
}
