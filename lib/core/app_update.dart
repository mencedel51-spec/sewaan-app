// SEWAAN — Pemberitahuan pembaruan di dalam aplikasi (0043,
// perintah Riki 12 Des 2026 00:00 WIB).
//
// Server (platform_settings) menyimpan build terbaru per
// aplikasi; aplikasi membandingkan dengan build dirinya saat
// Beranda dibuka. Ada yang lebih baru -> dialog ramah warga +
// tombol Unduh pembaruan (halaman Uptodown resmi). Bisa ditutup,
// diingatkan lagi paling cepat besok. Wajib (mandatory): dialog
// tidak bisa ditutup, tetap ada penjelasan jujur.
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

import 'supabase_client.dart';

/// Build aplikasi ini. WAJIB sama persis dengan pubspec.yaml
/// version (+N) setiap rilis; test/app_build_number_test.dart
/// menggagalkan build bila keduanya berbeda (cacat 24 Des 2026:
/// pubspec +77 tetapi angka ini 76, warga ditagih pembaruan
/// terus). Angka server hanya dinaikkan admin SETELAH APK baru
/// terbit di Uptodown dan lolos uji HP.
const appBuildNumber = 78;

/// Halaman unduh resmi warga (Uptodown), bukan tautan APK mentah.
const consumerDownloadUrl = 'https://sewaan.en.uptodown.com/android';
const partnerDownloadUrl =
    'https://sewaan-mitra.en.uptodown.com/android';

class AppUpdateInfo {
  const AppUpdateInfo({
    required this.latestBuild,
    required this.mandatory,
    required this.message,
  });

  final int latestBuild;
  final bool mandatory;
  final String message;
}

/// Keputusan tampil pengingat (murni, teruji).
bool shouldShowUpdateNotice({
  required int currentBuild,
  required int latestBuild,
  required bool mandatory,
  required DateTime? lastDismissedAt,
  required DateTime now,
}) {
  if (latestBuild <= currentBuild) return false;
  if (mandatory) return true;
  if (lastDismissedAt == null) return true;
  // Diingatkan lagi paling cepat besok (per hari, bukan per detik).
  return now.difference(lastDismissedAt) >= const Duration(days: 1);
}

Future<AppUpdateInfo?> fetchAppUpdateInfo({required bool isPartner}) async {
  try {
    final rows = await SewaanSupabase.client
        .from('platform_settings')
        .select('key, value')
        .inFilter('key', [
          isPartner
              ? 'app_update_partner_build'
              : 'app_update_consumer_build',
          'app_update_mandatory',
          'app_update_message',
        ]);
    final map = <String, String>{
      for (final row in rows as List<dynamic>)
        (row as Map)['key'] as String: row['value'] as String,
    };
    final latest = int.tryParse(
      map[isPartner
              ? 'app_update_partner_build'
              : 'app_update_consumer_build'] ??
          '',
    );
    if (latest == null) return null;
    return AppUpdateInfo(
      latestBuild: latest,
      mandatory: map['app_update_mandatory'] == '1',
      message:
          map['app_update_message'] ??
          'Versi baru SEWAAN sudah tersedia.',
    );
  } catch (_) {
    return null;
  }
}

/// Cek + tampilkan pengingat bila perlu. Kegagalan diam-diam
/// (pengingat tidak boleh mengganggu aplikasi).
Future<void> maybeShowAppUpdateNotice(
  BuildContext context, {
  required bool isPartner,
}) async {
  final info = await fetchAppUpdateInfo(isPartner: isPartner);
  if (info == null || !context.mounted) return;
  final prefs = await SharedPreferences.getInstance();
  final dismissedRaw = prefs.getString('app_update_dismissed_at');
  final dismissed = dismissedRaw == null
      ? null
      : DateTime.tryParse(dismissedRaw);
  if (!shouldShowUpdateNotice(
    currentBuild: appBuildNumber,
    latestBuild: info.latestBuild,
    mandatory: info.mandatory,
    lastDismissedAt: dismissed,
    now: DateTime.now(),
  )) {
    return;
  }
  if (!context.mounted) return;
  final url = isPartner ? partnerDownloadUrl : consumerDownloadUrl;
  await showDialog<void>(
    context: context,
    barrierDismissible: !info.mandatory,
    builder: (dialogContext) => PopScope(
      canPop: !info.mandatory,
      child: AlertDialog(
        title: const Text('Ada pembaruan SEWAAN'),
        content: Text(
          info.mandatory
              ? '${info.message}\n\nPembaruan ini wajib supaya '
                    'aplikasi tetap aman dan berfungsi. Ketuk '
                    'Unduh pembaruan, pasang APK barunya, lalu '
                    'buka lagi SEWAAN.'
              : info.message,
        ),
        actions: [
          if (!info.mandatory)
            TextButton(
              onPressed: () async {
                await prefs.setString(
                  'app_update_dismissed_at',
                  DateTime.now().toIso8601String(),
                );
                if (dialogContext.mounted) {
                  Navigator.of(dialogContext).pop();
                }
              },
              child: const Text('Nanti saja'),
            ),
          FilledButton.icon(
            onPressed: () async {
              await launchUrl(
                Uri.parse(url),
                mode: LaunchMode.externalApplication,
              );
              if (!info.mandatory && dialogContext.mounted) {
                Navigator.of(dialogContext).pop();
              }
            },
            icon: const Icon(Icons.download),
            label: const Text('Unduh pembaruan'),
          ),
        ],
      ),
    ),
  );
}
