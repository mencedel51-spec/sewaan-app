// SEWAAN — Peringatan Darurat, halaman admin (Phase 35).
//
// Admin melihat semua peringatan darurat mitra: yang AKTIF dulu
// (terbaru dulu), lalu yang sudah selesai. Tiap kartu: nama mitra,
// waktu, lokasi saat tombol ditekan (+ Buka di Maps), kode pesanan
// bila ada (+ lokasi live terbaru dari pesanan itu), dan tombol
// "Tandai selesai" (dengan catatan opsional).
//
// Tanpa FCM, halaman ini di-refresh tiap 30 detik selama terbuka
// (pola yang sama dengan polling inbox Phase 28) + pull-to-refresh
// — jadi peringatan baru muncul selagi admin membuka halaman ini.
// Peringatan juga masuk kotak masuk admin lewat trigger 0031.

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/emergency_alert.dart';
import '../../core/result.dart';
import '../../data/repositories/emergency_alert_repository.dart';
import 'admin_guard.dart';

class AdminEmergencyAlertsPage extends ConsumerStatefulWidget {
  const AdminEmergencyAlertsPage({super.key});

  @override
  ConsumerState<AdminEmergencyAlertsPage> createState() =>
      _AdminEmergencyAlertsPageState();
}

class _AdminEmergencyAlertsPageState
    extends ConsumerState<AdminEmergencyAlertsPage> {
  final _repo = EmergencyAlertRepository();
  late Future<Result<List<EmergencyAlert>>> _future;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _future = _repo.listAlerts();
    // Poll 30 detik selama halaman terbuka (tanpa FCM).
    _timer = Timer.periodic(const Duration(seconds: 30), (_) {
      if (!mounted) return;
      setState(() {
        _future = _repo.listAlerts();
      });
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _refresh() async {
    final future = _repo.listAlerts();
    setState(() {
      _future = future;
    });
    await future;
  }

  Future<void> _openMaps(String url) async {
    final uri = Uri.parse(url);
    if (await launchUrl(uri, mode: LaunchMode.externalApplication)) return;
    if (await launchUrl(uri, mode: LaunchMode.platformDefault)) return;
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Tidak bisa membuka peta.')),
    );
  }

  Future<void> _resolve(EmergencyAlert alert) async {
    final note = TextEditingController();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Tandai selesai?'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text(
              'Peringatan ini akan ditandai selesai. Tulis catatan '
              'bila perlu (mis. apa yang sudah dilakukan).',
            ),
            const SizedBox(height: 12),
            TextField(
              controller: note,
              maxLines: 2,
              decoration: const InputDecoration(
                labelText: 'Catatan (opsional)',
                border: OutlineInputBorder(),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Batal'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Tandai selesai'),
          ),
        ],
      ),
    );
    note.dispose();
    if (confirmed != true || !mounted) return;
    final result = await _repo.resolveAlert(
      alertId: alert['id'] as String,
      note: note.text,
    );
    if (!mounted) return;
    switch (result) {
      case Ok():
        await _refresh();
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Peringatan ditandai selesai.')),
        );
      case Fail(:final message):
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(message)),
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!isAdminRole(ref)) {
      return const AdminDeniedPage(title: 'Peringatan Darurat');
    }
    return Scaffold(
      appBar: AppBar(title: const Text('Peringatan Darurat')),
      body: FutureBuilder<Result<List<EmergencyAlert>>>(
        future: _future,
        builder: (context, snap) {
          if (snap.connectionState == ConnectionState.waiting) {
            return const Center(child: CircularProgressIndicator());
          }
          final result = snap.data;
          if (result is Fail<List<EmergencyAlert>>) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(result.message, textAlign: TextAlign.center),
                    const SizedBox(height: 12),
                    FilledButton(
                      onPressed: _refresh,
                      child: const Text('Coba lagi'),
                    ),
                  ],
                ),
              ),
            );
          }
          final alerts = (result as Ok<List<EmergencyAlert>>?)?.value ?? [];
          if (alerts.isEmpty) {
            return const Center(
              child: Padding(
                padding: EdgeInsets.all(24),
                child: Text(
                  'Belum ada peringatan darurat.',
                  textAlign: TextAlign.center,
                ),
              ),
            );
          }
          return RefreshIndicator(
            onRefresh: _refresh,
            child: ListView.builder(
              padding: const EdgeInsets.all(16),
              itemCount: alerts.length,
              itemBuilder: (context, index) {
                final alert = alerts[index];
                return FutureBuilder<Result<EmergencyAlert?>>(
                  future: (alert['booking_id'] as String?) == null
                      ? Future.value(const Ok<EmergencyAlert?>(null))
                      : _repo.latestLiveLocation(
                          alert['booking_id'] as String,
                        ),
                  builder: (context, liveSnap) {
                    final live = liveSnap.data;
                    final liveRow =
                        live is Ok<EmergencyAlert?> ? live.value : null;
                    return EmergencyAlertCard(
                      alert: alert,
                      liveLocation: liveRow,
                      onOpenMaps: _openMaps,
                      onResolve: (alert['status'] as String?) == 'active'
                          ? () => _resolve(alert)
                          : null,
                    );
                  },
                );
              },
            ),
          );
        },
      ),
    );
  }
}

/// Satu kartu peringatan (stateless — bisa diuji tanpa Supabase).
class EmergencyAlertCard extends StatelessWidget {
  const EmergencyAlertCard({
    required this.alert,
    required this.onOpenMaps,
    this.liveLocation,
    this.onResolve,
    super.key,
  });

  final EmergencyAlert alert;

  /// Lokasi live terbaru dari pesanan terkait (null bila tidak ada).
  final EmergencyAlert? liveLocation;

  /// Dipanggil dengan URL Maps saat "Buka di Maps" ditekan.
  final ValueChanged<String> onOpenMaps;

  /// null bila peringatan sudah selesai (tombol disembunyikan).
  final VoidCallback? onResolve;

  String _partnerName() {
    final profile = alert['partner_profiles'];
    if (profile is Map<String, dynamic>) {
      return (profile['display_name'] as String?) ?? 'Mitra';
    }
    return 'Mitra';
  }

  @override
  Widget build(BuildContext context) {
    final status = (alert['status'] as String?) ?? 'active';
    final isActive = status == 'active';
    final lat = (alert['lat'] as num?)?.toDouble();
    final lng = (alert['lng'] as num?)?.toDouble();
    final booking = alert['bookings'];
    final bookingCode = booking is Map<String, dynamic>
        ? (booking['booking_code'] as String?)
        : null;
    final liveLat = (liveLocation?['lat'] as num?)?.toDouble();
    final liveLng = (liveLocation?['lng'] as num?)?.toDouble();
    final liveAt = liveLocation?['recorded_at'] as String?;
    return Card(
      color: isActive ? Colors.red.shade50 : null,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    _partnerName(),
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: isActive
                        ? Colors.red.shade700
                        : Theme.of(context).colorScheme.surfaceContainerHighest,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Text(
                    emergencyAlertStatusLabel(status),
                    style: TextStyle(
                      color: isActive
                          ? Colors.white
                          : Theme.of(context).colorScheme.onSurfaceVariant,
                      fontWeight: FontWeight.w700,
                      fontSize: 12,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              emergencyAlertTimeText(
                (alert['created_at'] as String?) ?? '',
              ),
            ),
            if (bookingCode != null) ...[
              const SizedBox(height: 4),
              Text('Pesanan: $bookingCode'),
            ],
            const SizedBox(height: 8),
            if (lat != null && lng != null) ...[
              Text('Lokasi saat ditekan: $lat, $lng'),
              const SizedBox(height: 4),
              OutlinedButton.icon(
                onPressed: () => onOpenMaps(emergencyMapsUrl(lat, lng)),
                icon: const Icon(Icons.map_outlined),
                label: const Text('Buka di Maps'),
              ),
            ] else
              const Text('Lokasi tidak diketahui (GPS tidak didapat).'),
            if (liveLat != null && liveLng != null) ...[
              const SizedBox(height: 8),
              Text(
                'Lokasi live terbaru'
                '${liveAt != null ? ' (${emergencyAlertTimeText(liveAt)})' : ''}: '
                '$liveLat, $liveLng',
              ),
              const SizedBox(height: 4),
              OutlinedButton.icon(
                onPressed: () =>
                    onOpenMaps(emergencyMapsUrl(liveLat, liveLng)),
                icon: const Icon(Icons.my_location),
                label: const Text('Buka lokasi live di Maps'),
              ),
            ],
            if (!isActive) ...[
              const SizedBox(height: 8),
              Text(
                'Selesai'
                '${(alert['resolved_at'] as String?) != null ? ' (${emergencyAlertTimeText(alert['resolved_at'] as String)})' : ''}'
                '${(alert['resolution_note'] as String?)?.isNotEmpty == true ? ' — ${alert['resolution_note']}' : ''}',
              ),
            ],
            if (isActive && onResolve != null) ...[
              const SizedBox(height: 12),
              FilledButton(
                onPressed: onResolve,
                child: const Text('Tandai selesai'),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
