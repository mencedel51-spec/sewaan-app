// SEWAAN - Pelacakan live mitra (OpenStreetMap + flutter_map, tanpa Google Maps).
// MITRA dulu: mitra membagikan lokasi HANYA saat pesanan aktif (accepted /
// on_the_way / in_progress) dan HANYA selama aplikasi mitra terbuka
// (foreground). Tidak ada izin lokasi background, tidak ada pelacakan di
// luar pesanan berjalan.
import 'dart:async';

import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Satu titik lokasi live mitra untuk satu pesanan.
class LiveLocation {
  const LiveLocation({
    required this.bookingId,
    required this.partnerId,
    required this.lat,
    required this.lng,
    this.accuracyM,
    this.headingDeg,
    this.speedMps,
    required this.recordedAt,
  });

  factory LiveLocation.fromJson(Map<String, dynamic> json) {
    return LiveLocation(
      bookingId: json['booking_id'] as String,
      partnerId: json['partner_id'] as String,
      lat: (json['lat'] as num).toDouble(),
      lng: (json['lng'] as num).toDouble(),
      accuracyM: (json['accuracy_m'] as num?)?.toDouble(),
      headingDeg: (json['heading_deg'] as num?)?.toDouble(),
      speedMps: (json['speed_mps'] as num?)?.toDouble(),
      recordedAt: DateTime.parse(json['recorded_at'] as String),
    );
  }

  final String bookingId;
  final String partnerId;
  final double lat;
  final double lng;
  final double? accuracyM;
  final double? headingDeg;
  final double? speedMps;
  final DateTime recordedAt;

  LatLng get point => LatLng(lat, lng);
}

/// Izin / layanan lokasi tidak tersedia. Pesan sudah dalam Bahasa Indonesia
/// yang jelas agar bisa langsung ditampilkan ke pengguna.
class LocationPermissionException implements Exception {
  const LocationPermissionException(this.message);
  final String message;
  @override
  String toString() => message;
}

class LiveLocationService {
  LiveLocationService({SupabaseClient? client})
    : _sb = client ?? Supabase.instance.client;

  static const String _table = 'partner_live_locations';

  /// Status pesanan saat pelacakan live diizinkan.
  static const Set<String> liveStatuses = {
    'accepted',
    'on_the_way',
    'in_progress',
  };

  static bool isLiveStatus(String status) => liveStatuses.contains(status);

  final SupabaseClient _sb;
  StreamSubscription<Position>? _positionSub;
  String? _sharingBookingId;

  bool get isSharing => _sharingBookingId != null;
  String? get sharingBookingId => _sharingBookingId;

  /// Meminta posisi saat ini. Meminta izin lokasi Android (foreground) bila
  /// belum diberikan; melempar [LocationPermissionException] dengan pesan
  /// yang bisa ditampilkan bila GPS mati / izin ditolak.
  Future<Position> currentPosition() async {
    final serviceEnabled = await Geolocator.isLocationServiceEnabled();
    if (!serviceEnabled) {
      throw const LocationPermissionException(
        'Layanan lokasi (GPS) belum aktif. Aktifkan GPS di perangkat, lalu coba lagi.',
      );
    }
    var permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
    }
    if (permission == LocationPermission.denied) {
      throw const LocationPermissionException(
        'Izin lokasi ditolak. Berbagi lokasi membutuhkan izin lokasi saat aplikasi dipakai.',
      );
    }
    if (permission == LocationPermission.deniedForever) {
      throw const LocationPermissionException(
        'Izin lokasi ditolak permanen. Buka Pengaturan > Aplikasi > SEWAAN MITRA > Izin, lalu izinkan Lokasi.',
      );
    }
    return Geolocator.getCurrentPosition(
      desiredAccuracy: LocationAccuracy.high,
    );
  }

  /// MITRA: mulai membagikan lokasi untuk satu pesanan aktif. Mengirim
  /// posisi pertama, lalu setiap perpindahan >= 10 meter selama aplikasi
  /// terbuka. Berhenti sendiri lewat [stopSharing] saat pesanan selesai.
  Future<void> startSharing({
    required String partnerId,
    required String bookingId,
  }) async {
    await stopSharing();
    final first = await currentPosition();
    await _send(partnerId, bookingId, first);
    _sharingBookingId = bookingId;
    _positionSub =
        Geolocator.getPositionStream(
          locationSettings: const LocationSettings(
            accuracy: LocationAccuracy.high,
            distanceFilter: 10,
          ),
        ).listen(
          (position) => _send(partnerId, bookingId, position),
          onError: (_) {},
        );
  }

  Future<void> _send(String partnerId, String bookingId, Position p) async {
    try {
      await _sb.from(_table).upsert({
        'partner_id': partnerId,
        'booking_id': bookingId,
        'lat': p.latitude,
        'lng': p.longitude,
        'accuracy_m': p.accuracy,
        'heading_deg': p.heading,
        'speed_mps': p.speed,
        'recorded_at': DateTime.now().toUtc().toIso8601String(),
      }, onConflict: 'booking_id');
    } catch (_) {
      // Jaringan putus sesaat: titik berikutnya akan dikirim lagi.
    }
  }

  /// MITRA: berhenti membagikan lokasi dan menghapus baris live pesanan ini.
  Future<void> stopSharing() async {
    await _positionSub?.cancel();
    _positionSub = null;
    final bookingId = _sharingBookingId;
    _sharingBookingId = null;
    if (bookingId != null) {
      try {
        await _sb.from(_table).delete().eq('booking_id', bookingId);
      } catch (_) {}
    }
  }

  void dispose() {
    unawaited(_positionSub?.cancel());
    _positionSub = null;
  }

  // --- KONSUMEN: melihat lokasi live mitra pada pesanan miliknya ---

  Future<LiveLocation?> latestForBooking(String bookingId) async {
    final rows = await _sb
        .from(_table)
        .select()
        .eq('booking_id', bookingId)
        .limit(1);
    if (rows.isEmpty) return null;
    return LiveLocation.fromJson(rows.first);
  }

  /// Stream lokasi live: ambil titik terakhir, lalu ikuti perubahan Realtime
  /// (postgres_changes) + polling 20 detik sebagai cadangan bila Realtime
  /// terputus. Stream berakhir saat pendengar dibatalkan.
  Stream<LiveLocation?> watchBooking(String bookingId) {
    final controller = StreamController<LiveLocation?>();
    var closed = false;
    Timer? poll;
    RealtimeChannel? channel;

    Future<void> fetch() async {
      if (closed) return;
      try {
        controller.add(await latestForBooking(bookingId));
      } catch (_) {}
    }

    // Channel + polling hanya mulai saat stream benar-benar
    // didengarkan (build 68): membuat stream saja tidak boleh
    // membuka langganan Realtime/timer yang tidak pernah dibatalkan.
    controller.onListen = () {
      channel = _sb
          .channel('live-location-$bookingId')
          .onPostgresChanges(
          event: PostgresChangeEvent.all,
          schema: 'public',
          table: _table,
          filter: PostgresChangeFilter(
            type: PostgresChangeFilterType.eq,
            column: 'booking_id',
            value: bookingId,
          ),
          callback: (payload) {
            final record = payload.newRecord;
            if (record.isEmpty) return;
            try {
              controller.add(LiveLocation.fromJson(record));
            } catch (_) {}
            },
          )
          .subscribe();
      fetch();
      poll = Timer.periodic(const Duration(seconds: 20), (_) => fetch());
    };
    controller.onCancel = () {
      closed = true;
      poll?.cancel();
      if (channel != null) {
        _sb.removeChannel(channel!);
      }
    };
    return controller.stream;
  }

  /// Jarak garis lurus (Haversine) dalam kilometer.
  static double distanceKm(LatLng from, LatLng to) {
    return const Distance().as(LengthUnit.Kilometer, from, to);
  }

  static String formatDistanceKm(double km) {
    if (km < 1) return '${(km * 1000).round()} m';
    return '${km.toStringAsFixed(km < 10 ? 1 : 0)} km';
  }
}
