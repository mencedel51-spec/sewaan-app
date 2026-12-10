// SEWAAN - app flavor (consumer vs partner), Phase 6 split.
//
// One codebase, one Supabase backend, two apps built with Flutter flavors:
//   consumer : SEWAAN        (lib/main.dart,        --flavor consumer)
//   partner  : SEWAAN MITRA (lib/main_partner.dart, --flavor partner)
// The flavor is set once, before runApp, by the entry point. main.dart
// leaves it at [AppFlavor.consumer]; main_partner.dart sets it to partner.
// No code is duplicated between the apps; only the entry point, the
// launcher label / applicationId (Android flavors) and the initial
// route differ.

enum AppFlavor { consumer, partner }

class AppFlavorConfig {
  static AppFlavor current = AppFlavor.consumer;

  static bool get isPartner => current == AppFlavor.partner;
  static bool get isConsumer => current == AppFlavor.consumer;

  /// Launcher / MaterialApp title. Partner is ALL CAPS: "SEWAAN MITRA".
  static String get label =>
      isPartner ? 'SEWAAN MITRA' : 'SEWAAN';

  /// Initial route for the flavor.
  static String get initialRoute =>
      isPartner ? '/partner' : '/customer/home';
}
