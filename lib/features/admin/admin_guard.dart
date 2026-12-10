import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../auth/auth_provider.dart';

/// Admin-only UI gate. This hides admin pages from non-admins; it is NOT
/// the security boundary. The real enforcement is server-side: the router
/// redirect in lib/app/router.dart, the RLS policies in
/// supabase/migrations/0002_rls.sql (e.g. partner_profiles_update, using
/// user_id = auth.uid() or is_admin()) and the
/// guard_partner_profile_fields() trigger, which rejects any
/// verification_status change by a non-admin.
bool isAdminRole(WidgetRef ref) => ref.watch(authStateProvider).role == 'admin';

/// Shown instead of an admin page when the signed-in user is not an admin.
class AdminDeniedPage extends StatelessWidget {
  const AdminDeniedPage({super.key, required this.title});

  final String title;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(title)),
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.lock, size: 48),
              const SizedBox(height: 16),
              const Text(
                'Akses ditolak',
                style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 8),
              const Text(
                'Halaman ini hanya untuk admin SEWAAN.',
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 16),
              FilledButton(
                onPressed: () => context.go('/'),
                child: const Text('Kembali ke Beranda'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
