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
  await PartnerOrderNotifier.instance.init();
  await sewaan.main();
}
