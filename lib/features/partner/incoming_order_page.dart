// SEWAAN MITRA — Layar "pesanan masuk" gaya ojol (Phase 31).
//
// Dibuka saat mitra mengetuk notifikasi orderan baru (badan / tombol
// TERIMA / TOLAK) — termasuk lewat full-screen intent saat HP
// terkunci. Tampilannya mengikuti contoh gambar yang disetujui Riki
// (11 Des 2026, 04:39 WIB): kartu hijau emerald menonjol dengan
// "ORDERAN BARU", layanan + harga besar, chip pelanggan / alamat /
// jarak, hitung mundur, tombol TOLAK (abu-abu) dan TERIMA (hijau).
//
// Catatan jujur soal gambar contoh: itu KONSEP, bukan notifikasi
// Android asli. Notifikasi standar tidak bisa tampil persis seperti
// kartu itu — jadi kartu ini tinggal di LAYAR aplikasi, dan
// notifikasi standar tetap ada (dengan tombol TERIMA/TOLAK juga)
// sebagai jalan masuknya.
//
// Hitung mundur (DIKUNCI Riki 04:39 WIB): 30 detik = durasi satu
// putaran bunyi + getar keras, BUKAN auto-tolak. Pesanan tetap
// pending mengikuti SOP 15 menit + aturan backup mitra 15 menit.
// Hitung mundur berdetak tiap detik di layar ini (Timer Dart) dan
// direset ke 30 tiap putaran baru dimulai (lihat
// order_alert_cycle.dart).
//
// Batasan jujur: jarak hanya tampil bila pin rumah pelanggan ada DAN
// posisi terakhir HP mitra diketahui (tanpa meminta izin lokasi di
// momen ini — getLastKnownPosition, bukan currentPosition). Bila
// salah satu tidak ada, chip jarak disembunyikan — jangan tampilkan
// angka yang salah.

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import 'package:go_router/go_router.dart';
import 'package:latlong2/latlong.dart';

import '../../app/theme.dart';
import '../../core/money.dart';
import '../../core/order_alert_cycle.dart';
import '../../core/partner_order_notifier.dart';
import '../../core/date_format.dart';
import '../../core/errors.dart';
import '../../core/result.dart';
import '../../data/models/booking.dart';
import '../../data/repositories/partner_repository.dart';
import '../../widgets/customer_info_card.dart';
import '../maps/live_location_service.dart';
import 'accept_gate_check.dart';
import 'partner_booking_detail_page.dart';
import 'partner_today_schedule.dart';
import 'reject_reason.dart';

/// Rute layar "pesanan masuk" mitra.
String incomingOrderRoute(String bookingId) =>
    '/partner/pesanan-masuk/$bookingId';

/// Data tampilan kartu pesanan masuk (polos, bisa diuji tanpa Supabase).
class IncomingOrderData {
  const IncomingOrderData({
    required this.bookingId,
    required this.code,
    required this.serviceName,
    required this.customerName,
    required this.address,
    this.landmark,
    required this.totalLabel,
    this.distanceLabel,
    this.scheduleLabel,
    this.paymentLabel,
    this.quantityLabel,
  });

  final String bookingId;
  final String code;
  final String serviceName;
  final String customerName;
  final String address;
  final String? landmark;
  final String totalLabel;

  /// Label jarak garis lurus, mis. "0,8 km" / "850 m".
  /// null = tidak diketahui (chip jarak disembunyikan).
  final String? distanceLabel;

  /// Jadwal, cara bayar, jumlah — supaya mitra bisa memutuskan
  /// Terima/Tolak tanpa membuka Detail dulu (build 68).
  final String? scheduleLabel;
  final String? paymentLabel;
  final String? quantityLabel;

  /// Alamat yang ditampilkan di chip: alamat + patokan bila ada.
  String get addressLabel {
    final trimmed = address.trim();
    final mark = landmark?.trim() ?? '';
    if (mark.isEmpty) return trimmed;
    if (trimmed.isEmpty) return mark;
    return '$trimmed ($mark)';
  }
}

/// Kartu hijau "ORDERAN BARU" + tombol TOLAK / TERIMA.
///
/// Widget murni dari [IncomingOrderData] + [remainingSeconds] —
//  tidak menyentuh Supabase, jadi bisa diuji widget tanpa backend.
class IncomingOrderCard extends StatelessWidget {
  const IncomingOrderCard({
    required this.data,
    required this.remainingSeconds,
    required this.onAccept,
    required this.onReject,
    required this.onOpenDetail,
    this.busyAction,
    this.customerInfo,
    super.key,
  });

  final IncomingOrderData data;
  final int remainingSeconds;
  final VoidCallback onAccept;
  final VoidCallback onReject;
  final VoidCallback onOpenDetail;

  /// 'accepted' / 'rejected' saat transisi sedang berjalan (tombol
  /// dinonaktifkan supaya tidak ditekan dua kali).
  final String? busyAction;

  /// Phase 32: kartu Info Pelanggan (nama + pesanan selesai +
  /// "Pelanggan baru") — tampil di antara kartu hijau dan tombol
  /// TOLAK/TERIMA, supaya mitra melihatnya SEBELUM bertindak.
  final Widget? customerInfo;

  @override
  Widget build(BuildContext context) {
    final busy = busyAction != null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Card(
          color: SewaanColors.emerald,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(SewaanSizes.cardRadius),
          ),
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      width: 44,
                      height: 44,
                      decoration: BoxDecoration(
                        color: SewaanColors.emeraldDark,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      alignment: Alignment.center,
                      child: const Text(
                        'S',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 28,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    const Expanded(
                      child: Text(
                        'SEWAAN MITRA',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.w800,
                          fontSize: 15,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    const Text(
                      'ORDERAN BARU',
                      maxLines: 1,
                      style: TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.w800,
                        fontSize: 16,
                      ),
                    ),
                    const SizedBox(width: 6),
                    const Icon(
                      Icons.notifications_active,
                      color: Colors.white,
                      size: 22,
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                const Divider(color: Colors.white24, height: 1),
                const SizedBox(height: 14),
                Row(
                  children: [
                    const Icon(
                      Icons.handshake_outlined,
                      color: Colors.white,
                      size: 22,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Layanan: ${data.serviceName}',
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 17,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  data.totalLabel,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 40,
                    fontWeight: FontWeight.w900,
                    height: 1.1,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  'Kode pesanan: ${data.code}',
                  style: TextStyle(
                    color: Colors.white.withValues(alpha: 0.85),
                    fontSize: 13,
                  ),
                ),
                if (data.scheduleLabel != null) ...[
                  const SizedBox(height: 4),
                  Text(
                    'Jadwal: ${data.scheduleLabel}',
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
                if (data.paymentLabel != null ||
                    data.quantityLabel != null) ...[
                  const SizedBox(height: 4),
                  Text(
                    [
                      if (data.paymentLabel != null)
                        'Bayar: ${data.paymentLabel}',
                      if (data.quantityLabel != null)
                        'Jumlah: ${data.quantityLabel}',
                    ].join('  •  '),
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
                const SizedBox(height: 14),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    _chip(
                      icon: Icons.person,
                      title: 'Pelanggan:',
                      value: data.customerName,
                    ),
                    _chip(
                      icon: Icons.location_on,
                      title: '',
                      value: data.addressLabel,
                    ),
                    if (data.distanceLabel != null)
                      _chip(
                        icon: Icons.location_searching,
                        title: 'Jarak:',
                        value: data.distanceLabel!,
                      ),
                  ],
                ),
                const SizedBox(height: 16),
                Row(
                  children: [
                    const Icon(
                      Icons.timer_outlined,
                      color: Colors.white,
                      size: 26,
                    ),
                    const SizedBox(width: 8),
                    Flexible(
                      child: Text(
                        remainingSeconds > 0
                            ? countdownLabel(remainingSeconds)
                            : 'Waktu bunyi selesai — pesanan tetap '
                                'menunggu keputusanmu.',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: remainingSeconds > 0 ? 24 : 16,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                // Keterangan kecil: putih 85% (bukan 70%) — putih 70%
                // di atas emerald hanya 4.07, di bawah batas kontras
                // 4.5. 85% lolos (~5.2), tetap terasa sekunder.
                Text(
                  'Bukan auto-tolak — pesanan tetap menunggu sampai '
                  'kamu bertindak.',
                  style: TextStyle(
                    color: Colors.white.withValues(alpha: 0.85),
                    fontSize: 13,
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 16),
        if (customerInfo != null) ...[
          customerInfo!,
          const SizedBox(height: 16),
        ],
        Row(
          children: [
            Expanded(
              child: SizedBox(
                height: SewaanSizes.buttonHeight,
                child: FilledButton(
                  onPressed: busy ? null : onReject,
                  style: FilledButton.styleFrom(
                    backgroundColor: Colors.grey.shade700,
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(
                        SewaanSizes.buttonRadius,
                      ),
                    ),
                  ),
                  child: busyAction == 'rejected'
                      ? const SizedBox(
                          width: 22,
                          height: 22,
                          child: CircularProgressIndicator(
                            color: Colors.white,
                            strokeWidth: 2.5,
                          ),
                        )
                      : const Text(
                          'TOLAK',
                          style: TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: SizedBox(
                height: SewaanSizes.buttonHeight,
                child: FilledButton(
                  onPressed: busy ? null : onAccept,
                  style: FilledButton.styleFrom(
                    backgroundColor: SewaanColors.emerald,
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(
                        SewaanSizes.buttonRadius,
                      ),
                    ),
                  ),
                  child: busyAction == 'accepted'
                      ? const SizedBox(
                          width: 22,
                          height: 22,
                          child: CircularProgressIndicator(
                            color: Colors.white,
                            strokeWidth: 2.5,
                          ),
                        )
                      : const Text(
                          'TERIMA',
                          style: TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        TextButton(
          onPressed: busy ? null : onOpenDetail,
          child: const Text('Lihat detail lengkap'),
        ),
      ],
    );
  }

  /// Chip info di dalam kartu hijau: latar sedikit lebih terang dari
  /// kartu (putih 12%), teks putih. Kontras putih di atas
  /// emerald+putih-12% tetap di atas 4.5 (diuji di
  /// incoming_order_page_test.dart).
  Widget _chip({
    required IconData icon,
    required String title,
    required String value,
  }) {
    final text = title.isEmpty ? value : '$title $value';
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, color: Colors.white, size: 18),
          const SizedBox(width: 6),
          Flexible(
            child: Text(
              text,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 14,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _Loaded {
  const _Loaded({
    required this.data,
    required this.booking,
    this.completedCount,
    this.infoFailed = false,
  });

  final IncomingOrderData data;
  final Booking booking;

  /// Phase 32 (Info Pelanggan): jumlah pesanan selesai pelanggan di
  /// seluruh SEWAAN (null = gagal dimuat). [infoFailed] true bila RPC
  /// gagal (mis. migrasi 0029 belum di-push).
  final int? completedCount;
  final bool infoFailed;
}

class IncomingOrderPage extends StatefulWidget {
  const IncomingOrderPage({required this.bookingId, super.key});

  final String bookingId;

  @override
  State<IncomingOrderPage> createState() => _IncomingOrderPageState();
}

class _IncomingOrderPageState extends State<IncomingOrderPage> {
  final _repo = PartnerRepository();
  late Future<_Loaded> _future;
  Timer? _countdownTimer;
  Timer? _statusTimer;
  DateTime _cycleStartedAt = DateTime.now();
  int _remaining = alertCycleSeconds;
  String? _busyAction;
  bool _checkingStatus = false;

  @override
  void initState() {
    super.initState();
    // Putaran yang sedang berjalan (bila layar dibuka dari notifikasi
    // yang baru dikirim) — kalau tidak ada, mulai dari sekarang.
    final last = PartnerOrderNotifier.instance.lastAlertCycle.value;
    if (last != null && last.bookingId == widget.bookingId) {
      _cycleStartedAt = last.startedAt;
    }
    PartnerOrderNotifier.instance.lastAlertCycle.addListener(_onAlertCycle);
    _future = _load();
    _countdownTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      setState(() {
        _remaining = remainingInCycle(
          cycleStartedAt: _cycleStartedAt,
          now: DateTime.now(),
        );
      });
    });
    // Pesanan bisa berubah dari tempat lain (diterima dari notifikasi
    // lain, ditolak, dibatalkan pelanggan) — periksa tiap 5 detik dan
    // tinggalkan layar ini bila sudah tidak pending. Gagal memuat
    // (offline sesaat) TIDAK menutup layar.
    _statusTimer = Timer.periodic(
      const Duration(seconds: 5),
      (_) => _checkStillPending(),
    );
  }

  void _onAlertCycle() {
    final event = PartnerOrderNotifier.instance.lastAlertCycle.value;
    if (event == null || event.bookingId != widget.bookingId) return;
    if (!mounted) return;
    setState(() {
      _cycleStartedAt = event.startedAt;
      _remaining = alertCycleSeconds;
    });
  }

  Future<_Loaded> _load() async {
    final profile = await _repo.myProfile();
    if (!profile.isOk || profile.value == null) {
      throw Exception(profile.message ?? 'Profil mitra tidak ditemukan.');
    }
    final partnerId = profile.value!['id'] as String;
    final result = await _repo.getBookingById(widget.bookingId, partnerId);
    final Booking booking;
    switch (result) {
      case Ok(:final value):
        if (!isOwnPartnerBooking(value, partnerId)) {
          throw Exception('Pesanan tidak ditemukan.');
        }
        booking = value;
      case Fail(:final message):
        throw Exception(message);
    }
    final names = await _repo.bookedCustomerNames([booking.customerId]);
    final customerName = customerDisplayName(
      names.isOk ? names.value![booking.customerId] : null,
    );
    var serviceName = 'Layanan';
    final services = await _repo.myServices(partnerId);
    if (services.isOk) {
      for (final row in services.value ?? <Map<String, dynamic>>[]) {
        if (row['id']?.toString() == booking.partnerServiceId) {
          final service = row['services'];
          final name = service is Map<String, dynamic>
              ? service['name']?.toString()
              : null;
          if (name != null && name.isNotEmpty) serviceName = name;
          break;
        }
      }
    }
    // Jarak garis lurus ke pin rumah pelanggan — HANYA bila pin ada
    // DAN posisi terakhir HP diketahui. getLastKnownPosition TIDAK
    // meminta izin (tidak seperti currentPosition) supaya tidak ada
    // dialog izin di tengah orderan masuk. Gagal apa pun -> chip
    // jarak disembunyikan, layar tetap jalan.
    String? distanceLabel;
    try {
      if (booking.hasPin) {
        final pos = await Geolocator.getLastKnownPosition();
        if (pos != null) {
          final km = LiveLocationService.distanceKm(
            LatLng(pos.latitude, pos.longitude),
            LatLng(booking.latitude!, booking.longitude!),
          );
          distanceLabel = LiveLocationService.formatDistanceKm(km)
              .replaceAll('.', ',');
        }
      }
    } catch (_) {
      distanceLabel = null;
    }
    // Phase 32 (Info Pelanggan): jumlah pesanan selesai pelanggan di
    // seluruh SEWAAN. Gagal (mis. migrasi 0029 belum di-push) tidak
    // memblokir layar — kartu menampilkan "belum bisa dimuat".
    final countResult = await _repo.customerCompletedOrdersCount(
      booking.customerId,
    );
    return _Loaded(
      booking: booking,
      data: IncomingOrderData(
        bookingId: booking.id,
        code: booking.bookingCode,
        serviceName: serviceName,
        customerName: customerName,
        address: booking.addressSnapshot,
        landmark: booking.landmark,
        totalLabel: formatRupiah(booking.totalPrice),
        distanceLabel: distanceLabel,
        scheduleLabel: formatJadwalIndonesia(booking.scheduledAt),
        paymentLabel: labelMetodeBayar(booking.paymentMethod),
        quantityLabel: '${booking.quantity}',
      ),
      completedCount: countResult.isOk ? countResult.value : null,
      infoFailed: !countResult.isOk,
    );
  }

  Future<void> _checkStillPending() async {
    if (!mounted || _checkingStatus || _busyAction != null) return;
    _checkingStatus = true;
    try {
      await _checkStillPendingInner();
    } finally {
      _checkingStatus = false;
    }
  }

  Future<void> _checkStillPendingInner() async {
    if (!mounted) return;
    final profile = await _repo.myProfile();
    if (!profile.isOk || profile.value == null) return;
    final partnerId = profile.value!['id'] as String;
    final result = await _repo.getBookingById(widget.bookingId, partnerId);
    if (!mounted) return;
    if (result is! Ok<Booking>) return;
    final status = result.value.status;
    if (status == 'pending') return;
    if (status == 'accepted') {
      context.pushReplacement(partnerBookingDetailRoute(widget.bookingId));
      return;
    }
    if (mounted) context.pop();
  }

  Future<void> _accept() async {
    // Gerbang bersama fail-closed (build 68): HP + rekening wajib
    // terisi; pemeriksaan gagal = tidak menerima.
    final gateMessage = await checkPartnerAcceptGate();
    if (!mounted) return;
    if (gateMessage != null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(gateMessage)),
      );
      await PartnerOrderNotifier.instance.cancelNewOrder(widget.bookingId);
      if (!mounted) return;
      context.push('/partner/profil');
      return;
    }
    setState(() => _busyAction = 'accepted');
    final r = await _repo.transitionBooking(
      bookingId: widget.bookingId,
      toStatus: 'accepted',
    );
    if (!mounted) return;
    setState(() => _busyAction = null);
    if (r is Fail<void>) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(r.message)));
      return;
    }
    await PartnerOrderNotifier.instance.cancelNewOrder(widget.bookingId);
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(const SnackBar(content: Text('Pesanan diterima.')));
    context.pushReplacement(partnerBookingDetailRoute(widget.bookingId));
  }

  Future<void> _reject() async {
    final reason = await askRejectReason(
      context,
      description:
          'Pesanan ditandai ditolak dan pelanggan diberi tahu. Alasan '
          'wajib dipilih.',
      categories: partnerCancelReasons,
      allowRescheduleProposal: true,
      fieldLabel: 'Keterangan tambahan (opsional)',
      hint: 'cth: ada pesanan lain di jam yang sama',
    );
    if (reason == null || !mounted) return;
    setState(() => _busyAction = 'rejected');
    final r = await _repo.transitionBooking(
      bookingId: widget.bookingId,
      toStatus: 'rejected',
      note: transitionNote(toStatus: 'rejected', reason: reason),
    );
    if (!mounted) return;
    setState(() => _busyAction = null);
    if (r is Fail<void>) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(r.message)));
      return;
    }
    await PartnerOrderNotifier.instance.cancelNewOrder(widget.bookingId);
    final reassignMessage = await reassignAfterReject(widget.bookingId);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('Pesanan ditolak. $reassignMessage')),
    );
    context.pop();
  }

  @override
  void dispose() {
    PartnerOrderNotifier.instance.lastAlertCycle.removeListener(_onAlertCycle);
    _countdownTimer?.cancel();
    _statusTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text('Orderan baru'.toUpperCase())),
      body: FutureBuilder<_Loaded>(
        future: _future,
        builder: (context, snap) {
          if (snap.connectionState == ConnectionState.waiting) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snap.hasError || snap.data == null) {
            return _errorState(snap.error);
          }
          final loaded = snap.data!;
          if (loaded.booking.status != 'pending') {
            return _resolvedState(loaded.booking.status);
          }
          return SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: IncomingOrderCard(
              data: loaded.data,
              remainingSeconds: _remaining,
              busyAction: _busyAction,
              customerInfo: CustomerInfoCard(
                customerName: loaded.data.customerName,
                completedCount: loaded.completedCount,
                hasError: loaded.infoFailed,
              ),
              onAccept: _accept,
              onReject: _reject,
              onOpenDetail: () =>
                  context.push(partnerBookingDetailRoute(widget.bookingId)),
            ),
          );
        },
      ),
    );
  }

  /// Pesanan sudah tidak pending saat layar dibuka (diterima / ditolak /
  /// dibatalkan dari tempat lain). Jangan tampilkan kartu orderan masuk
  /// untuk pesanan yang sudah selesai diputuskan.
  Widget _resolvedState(String status) {
    final label = Booking.statusLabels[status] ?? status;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.info_outline, size: 48),
            const SizedBox(height: 12),
            Text(
              'Pesanan ini sudah $label.',
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 16),
            FilledButton(
              onPressed: () => context.pushReplacement(
                partnerBookingDetailRoute(widget.bookingId),
              ),
              child: const Text('Lihat detail'),
            ),
            const SizedBox(height: 8),
            TextButton(
              onPressed: () => context.pop(),
              child: const Text('Kembali'),
            ),
          ],
        ),
      ),
    );
  }

  /// Gagal memuat (offline / pesanan tidak ditemukan): jangan jebak
  /// mitra di layar kosong — beri jalan ke detail atau kembali.
  Widget _errorState(Object? error) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.signal_wifi_off, size: 48),
            const SizedBox(height: 12),
            Text(
              'Pesanan tidak bisa dimuat. ${SewaanErrorMessages.from(error)}',
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 16),
            FilledButton(
              onPressed: () => context.pushReplacement(
                partnerBookingDetailRoute(widget.bookingId),
              ),
              child: const Text('Buka detail'),
            ),
            const SizedBox(height: 8),
            TextButton(
              onPressed: () => context.pop(),
              child: const Text('Kembali'),
            ),
          ],
        ),
      ),
    );
  }
}
