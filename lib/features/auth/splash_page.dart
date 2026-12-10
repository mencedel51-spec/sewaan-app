// SEWAAN — Splash: tampilkan logo resmi, lalu arahkan sesuai peran.
// Logo: consumer = logo-sewaan-splash.jpg (full logo, white bg); partner keeps SewaanLogo.
import 'package:flutter/material.dart';

import '../../app/theme.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/app_flavor.dart';
import '../../app/constants.dart';
import '../../widgets/sewaan_logo.dart';
import 'auth_provider.dart';

class SplashPage extends ConsumerStatefulWidget {
  const SplashPage({super.key});
  @override
  ConsumerState<SplashPage> createState() => _SplashPageState();
}

class _SplashPageState extends ConsumerState<SplashPage> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _goNext());
  }

  Future<void> _goNext() async {
    await Future.delayed(const Duration(milliseconds: 1200));
    if (!mounted) return;
    final auth = ref.read(authStateProvider);
    if (!auth.isLoggedIn) {
      context.go('/auth/login');
      return;
    }
    switch (auth.role) {
      case 'partner':
        context.go('/partner');
      case 'admin':
        context.go('/admin');
      default:
        context.go('/customer');
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.white,
      body: Center(
        child: AppFlavorConfig.isPartner
            ? SewaanLogo(
                size: 180,
                showTagline: true,
                // Splash background is white in every theme mode, so the
                // tagline must be dark here, not the theme default.
                taglineColor: SewaanColors.onLight,
              )
            : Image.asset(
                SewaanConstants.splashLogoAsset,
                width: 320,
                fit: BoxFit.contain,
                errorBuilder: (_, _, _) => SewaanLogo(size: 180),
              ),
      ),
    );
  }
}
