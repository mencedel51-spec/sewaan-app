// SEWAAN — Routing (go_router)
// Struktur rute mengikuti peran (Phase 1 §3):
//   /              -> splash + tentukan peran -> beranda peran
//   /auth/*        -> login, daftar, lupa password
//   /customer/*    -> beranda, kategori, cari, pesan, pesanan, profil
//   /partner/*     -> beranda mitra, order masuk, jasa, area, pendapatan
//   /admin/*       -> dashboard, pengguna, mitra, kategori, pesanan, pengaduan
// Penjaga rute (redirect) membaca peran dari provider auth —
// halaman admin TIDAK bisa dibuka pelanggan/mitra (Phase 4 mengisi logika).
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../features/auth/auth_provider.dart';
import '../features/auth/login_page.dart';
import '../features/auth/register_page.dart';
import '../features/auth/splash_page.dart';
import '../features/customer/customer_home_page.dart';
import '../features/partner/partner_home_page.dart';
import '../features/admin/admin_dashboard_page.dart';

final sewaanRouterProvider = Provider<GoRouter>((ref) {
  final auth = ref.watch(authStateProvider);
  return GoRouter(
    initialLocation: '/',
    redirect: (context, state) {
      final loggedIn = auth.isLoggedIn;
      final location = state.matchedLocation;
      final isAuthRoute = location.startsWith('/auth');
      if (!loggedIn && !isAuthRoute && location != '/') {
        return '/auth/login';
      }
      if (loggedIn && isAuthRoute) {
        return '/';
      }
      // Penjaga peran untuk /admin — diisi penuh di Phase 4 + 7.
      if (location.startsWith('/admin') && auth.role != 'admin') {
        return '/';
      }
      return null;
    },
    routes: [
      GoRoute(path: '/', builder: (_, _) => const SplashPage()),
      GoRoute(path: '/auth/login', builder: (_, _) => const LoginPage()),
      GoRoute(path: '/auth/register', builder: (_, _) => const RegisterPage()),
      GoRoute(
        path: '/customer',
        builder: (_, _) => const CustomerHomePage(),
        routes: [
          // TODO Phase 5: /customer/kategori/:slug, /customer/pesan,
          //   /customer/pesanan/:id, /customer/riwayat, /customer/profil
        ],
      ),
      GoRoute(
        path: '/partner',
        builder: (_, _) => const PartnerHomePage(),
        routes: [
          // TODO Phase 6: /partner/order, /partner/jasa, /partner/area,
          //   /partner/pendapatan, /partner/profil
        ],
      ),
      GoRoute(
        path: '/admin',
        builder: (_, _) => const AdminDashboardPage(),
        routes: [
          // TODO Phase 7: /admin/pengguna, /admin/mitra, /admin/kategori,
          //   /admin/pesanan, /admin/pengaduan, /admin/laporan
        ],
      ),
    ],
    errorBuilder: (_, state) => Scaffold(
      appBar: AppBar(title: const Text('SEWAAN')),
      body: Center(child: Text('Halaman tidak ditemukan: ${state.matchedLocation}')),
    ),
  );
});
