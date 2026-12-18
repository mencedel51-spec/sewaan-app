// SEWAAN — Halaman masuk (login).
// Menggunakan logo resmi + tombol besar + pesan error yang bisa diperbaiki.
// Logika sign-in penuh di Phase 4 (AuthService.signIn).
import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/supabase_client.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/errors.dart';
import '../../core/validators.dart';
import '../../widgets/primary_button.dart';
import '../../widgets/sewaan_logo.dart';
import 'auth_provider.dart';

class LoginPage extends ConsumerStatefulWidget {
  const LoginPage({super.key});
  @override
  ConsumerState<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends ConsumerState<LoginPage> {
  final _formKey = GlobalKey<FormState>();
  final _email = TextEditingController();
  final _password = TextEditingController();
  bool _loading = false;
  String? _error;

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      await ref
          .read(authServiceProvider)
          .signIn(email: _email.text.trim(), password: _password.text);
    } catch (e) {
      setState(() => _error = SewaanErrorMessages.from(e));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  /// Dialog lupa kata sandi: kirim link reset ke email, tanpa halaman baru.
  Future<void> _showForgotPassword() async {
    final emailController = TextEditingController(text: _email.text.trim());
    final email = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Lupa kata sandi'),
        content: TextField(
          controller: emailController,
          keyboardType: TextInputType.emailAddress,
          decoration: const InputDecoration(
            labelText: 'Email',
            hintText: 'nama@email.com',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Batal'),
          ),
          FilledButton(
            onPressed: () =>
                Navigator.of(context).pop(emailController.text.trim()),
            child: const Text('Kirim link'),
          ),
        ],
      ),
    );
    if (email == null || email.isEmpty || !mounted) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      await ref.read(authServiceProvider).resetPassword(email: email);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Link reset kata sandi dikirim ke email Anda.'),
        ),
      );
    } catch (e) {
      if (mounted) setState(() => _error = SewaanErrorMessages.from(e));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: Form(
            key: _formKey,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const SizedBox(height: 32),
                const SewaanLogo(size: 140, showTagline: true),
                const SizedBox(height: 32),
                const Text(
                  'Masuk ke SEWAAN',
                  style: TextStyle(fontSize: 24, fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 8),
                const Text('Masukkan email dan kata sandi Anda.'),
                const SizedBox(height: 24),
                TextFormField(
                  controller: _email,
                  keyboardType: TextInputType.emailAddress,
                  decoration: const InputDecoration(
                    labelText: 'Email',
                    hintText: 'nama@email.com',
                  ),
                  validator: SewaanValidators.email,
                ),
                const SizedBox(height: 16),
                TextFormField(
                  controller: _password,
                  obscureText: true,
                  decoration: const InputDecoration(labelText: 'Kata Sandi'),
                  validator: SewaanValidators.password,
                ),
                const SizedBox(height: 16),
                if (_error != null)
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: const Color(0xFFFDECEA),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Text(
                      _error!,
                      style: const TextStyle(color: Color(0xFFC0392B)),
                    ),
                  ),
                const SizedBox(height: 16),
                PrimaryButton(
                  label: 'Masuk',
                  onPressed: _submit,
                  isLoading: _loading,
                ),
                const SizedBox(height: 12),
                TextButton(
                  onPressed: () => context.go('/auth/register'),
                  child: const Text('Belum punya akun? Daftar di sini'),
                ),
                TextButton(
                  onPressed: _showForgotPassword,
                  child: const Text('Lupa kata sandi?'),
                ),
                TextButton(
                  onPressed: () async {
                    final email = _email.text.trim();
                    if (email.isEmpty) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                          content: Text(
                            'Isi email dulu, lalu ketuk Kirim Ulang.',
                          ),
                        ),
                      );
                      return;
                    }
                    // Jujur soal hasil, tanpa membocorkan apakah
                    // email terdaftar: sukses = pesan generik;
                    // rate-limit/error = pesan tunggu/coba lagi,
                    // BUKAN pesan sukses palsu.
                    var message =
                        'Bila email terdaftar, tautan verifikasi '
                        'dikirim ulang. Cek Kotak Masuk, Spam, dan '
                        'Promosi. Pastikan email tidak salah ketik.';
                    try {
                      await SewaanSupabase.client.auth.resend(
                        type: OtpType.signup,
                        email: email,
                      );
                    } catch (e) {
                      final text = e.toString().toLowerCase();
                      message =
                          (text.contains('rate limit') ||
                              text.contains('too many') ||
                              text.contains('429') ||
                              text.contains('over_email_send_rate_limit'))
                          ? 'Terlalu sering meminta tautan. '
                                'Tunggu beberapa menit, lalu '
                                'coba lagi.'
                          : 'Tautan belum bisa dikirim. '
                                'Periksa koneksi internet, lalu '
                                'coba lagi.';
                    }
                    if (!context.mounted) return;
                    ScaffoldMessenger.of(context)
                        .showSnackBar(SnackBar(content: Text(message)));
                  },
                  child: const Text('Kirim Ulang Email Verifikasi'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
