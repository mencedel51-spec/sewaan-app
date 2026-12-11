// SEWAAN MITRA - partner app entry point (flavor: partner).
//
// Same codebase and same Supabase backend as the consumer app SEWAAN
// (lib/main.dart); only the flavor, launcher label and initial route
// differ. Build with:
//   flutter build apk --debug --flavor partner -t lib/main_partner.dart
//   --dart-define SUPABASE_URL=... --dart-define SUPABASE_ANON_KEY=...
//
// The shared bootstrap in main.dart reads AppFlavorConfig.current, so
// this file only has to set the flavor and delegate to the same main().

import 'package:flutter/widgets.dart';

import 'app/app_flavor.dart';
import 'main.dart' as sewaan;
import 'core/partner_order_notifier.dart';

Future<void> main() async {
  AppFlavorConfig.current = AppFlavor.partner;
  WidgetsFlutterBinding.ensureInitialized();
  // Phase 36: init notifier TIDAK BOLEH mematikan startup — bila
  // init melempar, notifier mencatatnya di diagnostics dan aplikasi
  // tetap jalan (notifikasi orderan tidak siap, tapi Beranda +
  // pesanan tetap bisa dibuka; status jujur tampil di kartu).
  // (init() sendiri juga sudah try/catch sejak Phase 36; ini lapis
  // kedua bila ada yang lolos.)
  try {
    await PartnerOrderNotifier.instance.init();
  } catch (_) {
    // Sudah dicatat di diagnostics oleh init(); lanjut bootstrap.
  }
  await sewaan.main();
}
