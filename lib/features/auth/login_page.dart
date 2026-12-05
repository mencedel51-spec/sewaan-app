// SEWAAN — Halaman masuk (login).
// Menggunakan logo resmi + tombol besar + pesan error yang bisa diperbaiki.
// Logika sign-in penuh di Phase 4 (AuthService.signIn).
import 'package:flutter/material.dart';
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
      await ref.read(authServiceProvider).signIn(
            email: _email.text.trim(),
            password: _password.text,
          );
    } catch (e) {
      setState(() => _error = SewaanErrorMessages.from(e));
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
                const Text('Masuk ke SEWAAN', style: TextStyle(fontSize: 24, fontWeight: FontWeight.bold)),
                const SizedBox(height: 8),
                const Text('Masukkan email dan kata sandi Anda.'),
                const SizedBox(height: 24),
                TextFormField(
                  controller: _email,
                  keyboardType: TextInputType.emailAddress,
                  decoration: const InputDecoration(labelText: 'Email', hintText: 'nama@email.com'),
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
                    child: Text(_error!, style: const TextStyle(color: Color(0xFFC0392B))),
                  ),
                const SizedBox(height: 16),
                PrimaryButton(label: 'Masuk', onPressed: _submit, isLoading: _loading),
                const SizedBox(height: 12),
                TextButton(
                  onPressed: () => context.go('/auth/register'),
                  child: const Text('Belum punya akun? Daftar di sini'),
                ),
                TextButton(
                  onPressed: () {
                    // TODO Phase 4: halaman lupa kata sandi.
                  },
                  child: const Text('Lupa kata sandi?'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
