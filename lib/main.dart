// SEWAAN — main.dart (lengkap, siap jalan setelah `flutter pub get`)
// Alur bootstrap:
//  1. Baca SUPABASE_URL + SUPABASE_ANON_KEY dari --dart-define
//     (JANGAN hardcode; JANGAN pakai service role key di klien).
//  2. Inisialisasi Supabase + local notifications.
//  3. Jalankan aplikasi dengan Riverpod + go_router.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'app/router.dart';
import 'app/app_flavor.dart';
import 'app/theme.dart';
import 'core/customer_order_notifier.dart';
import 'features/notification/local_notifications.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // Kunci dibaca dari --dart-define (lihat README: "Menjalankan aplikasi").
  // Tanpa nilai ini aplikasi berhenti dengan pesan yang jelas — bukan crash diam-diam.
  const supabaseUrl = String.fromEnvironment('SUPABASE_URL');
  const supabaseAnonKey = String.fromEnvironment('SUPABASE_ANON_KEY');
  if (supabaseUrl.isEmpty || supabaseAnonKey.isEmpty) {
    runApp(const SewaanConfigErrorApp());
    return;
  }

  await Supabase.initialize(url: supabaseUrl, anonKey: supabaseAnonKey);
  await LocalNotifications.init();
  await CustomerOrderNotifier.instance.init();

  runApp(const ProviderScope(child: SewaanApp()));
}

class SewaanApp extends ConsumerWidget {
  const SewaanApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final router = ref.watch(sewaanRouterProvider);
    return MaterialApp.router(
      title: AppFlavorConfig.label,
      debugShowCheckedModeBanner: false,
      theme: SewaanTheme.light,
      // Mode gelap: mengikuti token yang sama (Phase 2 menyempurnakan).
      darkTheme: SewaanTheme.dark,
      themeMode: ThemeMode.system,
      routerConfig: router,
      locale: const Locale('id', 'ID'),
    );
  }
}

/// Layar darurat bila konfigurasi Supabase belum diisi.
class SewaanConfigErrorApp extends StatelessWidget {
  const SewaanConfigErrorApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      home: Scaffold(
        backgroundColor: SewaanColors.background,
        body: SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Image.asset(
                  'assets/logo/logo-sewaan-final.jpg',
                  height: 120,
                  errorBuilder: (_, _, _) =>
                      const Icon(Icons.handyman, size: 64),
                ),
                const SizedBox(height: 24),
                const Text(
                  'SEWAAN belum dikonfigurasi',
                  style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 12),
                const Text(
                  'Jalankan aplikasi dengan --dart-define SUPABASE_URL dan '
                  'SUPABASE_ANON_KEY. Lihat README.md bagian "Menjalankan aplikasi".',
                  style: TextStyle(fontSize: 16, height: 1.5),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
