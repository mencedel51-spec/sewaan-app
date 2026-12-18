// SEWAAN - Peta pelacakan live untuk konsumen, di layar detail pesanan.
// Konsumen pemilik pesanan melihat penanda mitra bergerak selama pesanan
// berjalan (accepted / on_the_way / in_progress). Lokasi live HANYA
// terlihat oleh konsumen pemilik pesanan ini, bukan publik.
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:intl/intl.dart';
import 'package:latlong2/latlong.dart';

import '../booking/booking_location.dart';
import 'live_location_service.dart';
import 'service_location_picker.dart' show sewanMapCenter;
import 'sewaan_map.dart';

class LiveTrackingSection extends StatefulWidget {
  const LiveTrackingSection({
    super.key,
    required this.bookingId,
    this.partnerName = 'Mitra',
    required this.status,
    // Pin rumah pelanggan (bookings.latitude/longitude, migrasi 0021).
    // Bila null, ETA tidak bisa dihitung dan disembunyikan.
    this.homeLatitude,
    this.homeLongitude,
  });

  final String bookingId;
  final String partnerName;
  final String status;
  final double? homeLatitude;
  final double? homeLongitude;

  @override
  State<LiveTrackingSection> createState() => _LiveTrackingSectionState();
}

class _LiveTrackingSectionState extends State<LiveTrackingSection> {
  final LiveLocationService _service = LiveLocationService();
  final MapController _mapController = MapController();
  LiveLocation? _last;
  bool _movedToFix = false;

  /// Stream dibuat sekali di initState (S-16), bukan tiap build.
  late Stream<LiveLocation?> _stream;

  /// Peta mengikuti mitra hanya bila pelanggan mengizinkan;
  /// pelanggan tetap bisa menggeser peta sendiri.
  bool _follow = true;

  @override
  void initState() {
    super.initState();
    _stream = _service.watchBooking(widget.bookingId);
  }

  @override
  void didUpdateWidget(LiveTrackingSection oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.bookingId != widget.bookingId) {
      _last = null;
      _movedToFix = false;
      _stream = _service.watchBooking(widget.bookingId);
    }
  }

  String get _statusText => switch (widget.status) {
    'accepted' => 'Mitra sudah menerima pesanan dan akan berangkat.',
    'on_the_way' => 'Mitra lagi di jalan.',
    'in_progress' => 'Mitra sedang mengerjakan pesanan.',
    _ => 'Pesanan sedang berjalan.',
  };

  void _moveMap(LiveLocation loc) {
    if (!_follow) return;
    if (!_movedToFix) {
      _movedToFix = true;
      _mapController.move(loc.point, 15);
      return;
    }
    _mapController.move(loc.point, _mapController.camera.zoom);
  }

  /// Label ETA, atau null bila tidak bisa dihitung: status tidak relevan
  /// (mis. in_progress = mitra sudah sampai), pin rumah tidak ada, atau
  /// lokasi live mitra belum ada. Jangan tampilkan angka yang salah.
  String? _etaText(LiveLocation? loc) {
    if (!showEtaForStatus(widget.status)) return null;
    if (loc == null) return null;
    if (!hasOrderPin(widget.homeLatitude, widget.homeLongitude)) return null;
    final km = LiveLocationService.distanceKm(
      loc.point,
      LatLng(widget.homeLatitude!, widget.homeLongitude!),
    );
    return etaLabel(etaMinutesFromKm(km));
  }

  @override
  void dispose() {
    _service.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!LiveLocationService.isLiveStatus(widget.status)) {
      return const SizedBox.shrink();
    }
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.location_on, color: Colors.teal),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Lacak mitra',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(_statusText),
            const SizedBox(height: 2),
            Text(
              'Tidak usah khawatir, posisi mitra tampil di peta.',
              style: TextStyle(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 8),
            StreamBuilder<LiveLocation?>(
              stream: _stream,
              builder: (context, snapshot) {
                final loc = snapshot.data ?? _last;
                if (loc != null && loc != _last) {
                  _last = loc;
                  WidgetsBinding.instance.addPostFrameCallback((_) {
                    if (mounted) _moveMap(loc);
                  });
                }
                final center = loc?.point ?? sewanMapCenter;
                final etaText = _etaText(loc);
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SizedBox(
                      height: 220,
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(12),
                        child: SewaanMap(
                          center: center,
                          mapController: _mapController,
                          zoom: 14,
                          markers: loc == null
                              ? const []
                              : [
                                  partnerMarker(
                                    point: loc.point,
                                    label: widget.partnerName,
                                  ),
                                ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 8),
                    if (etaText != null)
                      Text(
                        etaText,
                        style: const TextStyle(fontWeight: FontWeight.bold),
                      ),
                    if (snapshot.hasError && loc == null)
                      const Text(
                        'Lokasi mitra belum bisa dimuat. Periksa internet Anda.',
                      )
                    else if (loc == null &&
                        snapshot.connectionState ==
                            ConnectionState.waiting)
                      const Text('Memuat lokasi mitra\u2026')
                    else if (loc == null)
                      const Text(
                        'Mitra belum membagikan lokasi. Lokasi muncul setelah mitra mengaktifkan berbagi lokasi untuk pesanan ini.',
                      )
                    else
                      Text(
                        'Terakhir diperbarui ${DateFormat('HH:mm:ss').format(loc.recordedAt.toLocal())}${loc.accuracyM != null ? ' \u2022 Akurasi \u00b1${loc.accuracyM!.round()} m' : ''}',
                      ),
                  ],
                );
              },
            ),
            const SizedBox(height: 8),
            OutlinedButton.icon(
              onPressed: () {
                setState(() => _follow = !_follow);
                final loc = _last;
                if (_follow && loc != null) {
                  _movedToFix = false;
                  _moveMap(loc);
                }
              },
              icon: Icon(_follow ? Icons.gps_fixed : Icons.my_location),
              label: Text(
                _follow ? 'Berhenti mengikuti mitra' : 'Ikuti mitra',
              ),
            ),
            const SizedBox(height: 8),
            Text(
              'Lokasi ini hanya terlihat oleh Anda sebagai pemilik pesanan ini, selama pesanan berjalan.',
              style: TextStyle(
                fontSize: 12,
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
