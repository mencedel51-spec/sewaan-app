// SEWAAN — Halaman daftar (registrasi pelanggan).
// Registrasi publik HANYA membuat role=customer (Phase 1 §7.1).
// Pendaftaran mitra + kenaikan ke admin lewat jalur masing-masing.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../core/errors.dart';
import '../../core/validators.dart';
import '../../widgets/primary_button.dart';
import '../../widgets/sewaan_logo.dart';
import 'auth_provider.dart';

class RegisterPage extends ConsumerStatefulWidget {
  const RegisterPage({super.key});
  @override
  ConsumerState<RegisterPage> createState() => _RegisterPageState();
}

class _RegisterPageState extends ConsumerState<RegisterPage> {
  final _formKey = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _email = TextEditingController();
  final _phone = TextEditingController();
  final _password = TextEditingController();
  bool _loading = false;
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    _email.dispose();
    _phone.dispose();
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
      await ref.read(authServiceProvider).signUp(
            fullName: _name.text.trim(),
            email: _email.text.trim(),
            password: _password.text,
            phone: _phone.text.trim().isEmpty ? null : _phone.text.trim(),
          );
    // Bila konfirmasi email aktif di Supabase, sign-up berhasil tapi
    // belum ada sesi: beri tahu pengguna untuk memeriksa emailnya.
    // Bila tidak aktif, pengguna sudah masuk dan router mengalihkan.
    if (mounted && !ref.read(authStateProvider).isLoggedIn) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Akun dibuat. Cek email Anda untuk mengonfirmasi, lalu masuk.',
          ),
        ),
      );
    }
    } catch (e) {
      setState(() => _error = SewaanErrorMessages.from(e));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Daftar Akun')),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: Form(
            key: _formKey,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const SewaanLogo(size: 96),
                const SizedBox(height: 24),
                const Text('Buat akun SEWAAN', style: TextStyle(fontSize: 24, fontWeight: FontWeight.bold)),
                const SizedBox(height: 8),
                const Text('Gratis. Data Anda hanya dipakai untuk pesanan dan verifikasi.'),
                const SizedBox(height: 24),
                TextFormField(
                  controller: _name,
                  decoration: const InputDecoration(labelText: 'Nama Lengkap'),
                  validator: SewaanValidators.fullName,
                ),
                const SizedBox(height: 16),
                TextFormField(
                  controller: _email,
                  keyboardType: TextInputType.emailAddress,
                  decoration: const InputDecoration(labelText: 'Email', hintText: 'nama@email.com'),
                  validator: SewaanValidators.email,
                ),
                const SizedBox(height: 16),
                TextFormField(
                  controller: _phone,
                  keyboardType: TextInputType.phone,
                  decoration: const InputDecoration(
                    labelText: 'Nomor HP/WhatsApp (wajib)',
                    hintText: '081234567890',
                  ),
                  validator: (v) => v == null || v.trim().isEmpty
                      ? 'Nomor HP/WhatsApp wajib diisi.'
                      : SewaanValidators.phone(v),
                ),
                const SizedBox(height: 16),
                TextFormField(
                  controller: _password,
                  obscureText: true,
                  decoration: const InputDecoration(labelText: 'Kata Sandi (minimal 8 karakter)'),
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
                PrimaryButton(label: 'Daftar', onPressed: _submit, isLoading: _loading),
                const SizedBox(height: 12),
                TextButton(
                  onPressed: () => context.go('/auth/login'),
                  child: const Text('Sudah punya akun? Masuk di sini'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
