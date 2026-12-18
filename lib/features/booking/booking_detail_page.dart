// SEWAAN — Detail pesanan + lacak status (scaffold; logika penuh Phase 8).
// Status diubah HANYA lewat transition_booking() — tombol di sini
// memanggil BookingRepository.transition(), bukan update langsung.
import 'cash_confirmation_section.dart';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/date_format.dart';
import '../../core/money.dart';
import '../../core/supabase_client.dart';
import '../payment/qris_payment_page.dart';
import '../../app/theme.dart';
import '../../app/app_flavor.dart';
import '../../core/errors.dart';
import '../../data/models/booking.dart';
import 'booking_timeline.dart';
import 'receipt_page.dart';
import '../partner/reject_reason.dart';
import 'order_help.dart';
import '../maps/live_tracking_section.dart';
import '../../data/repositories/booking_repository.dart';
import '../../widgets/primary_button.dart';

class BookingDetailPage extends StatefulWidget {
  const BookingDetailPage({super.key, required this.booking});
  final Booking booking;

  @override
  State<BookingDetailPage> createState() => _BookingDetailPageState();
}

class _BookingDetailPageState extends State<BookingDetailPage> {
  late Booking _booking;
  bool _loading = false;
  String? _error;

  /// Baris payments pesanan ini (K-02): status pembayaran nyata
  /// dari database. Klaim "sudah bayar" bukan lunas — lunas hanya
  /// bila status 'paid' (dikonfirmasi admin).
  Map<String, dynamic>? _payment;
  bool _paymentLoading = true;
  bool _paymentError = false;

  @override
  void initState() {
    super.initState();
    _booking = widget.booking;
    _loadPayment();
  }

  Future<void> _loadPayment() async {
    setState(() {
      _paymentLoading = true;
      _paymentError = false;
    });
    try {
      final row = await SewaanSupabase.client
          .from('payments')
          .select('method, status, transfer_claimed_at')
          .eq('booking_id', _booking.id)
          .order('created_at')
          .limit(1)
          .maybeSingle();
      if (!mounted) return;
      setState(() {
        _payment = row;
        _paymentLoading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _paymentLoading = false;
        _paymentError = true;
      });
    }
  }

  bool get _isQris =>
      _booking.paymentMethod == 'qris' || _payment?['method'] == 'qris';
  bool get _paymentPaid => _payment?['status'] == 'paid';
  bool get _paymentClaimed => _payment?['transfer_claimed_at'] != null;
  bool get _canPayQris =>
      _isQris &&
      !_paymentPaid &&
      _booking.status != 'cancelled' &&
      _booking.status != 'rejected' &&
      !AppFlavorConfig.isPartner;

  String get _paymentStatusText {
    final method = labelMetodeBayar(
      (_payment?['method'] as String?) ?? _booking.paymentMethod,
    );
    if (_paymentPaid) {
      return _isQris
          ? 'Pembayaran $method: Lunas (dikonfirmasi admin).'
          : 'Pembayaran $method: Lunas.';
    }
    if (_isQris && _paymentClaimed) {
      return 'Pembayaran $method: sudah Anda tandai dibayar, '
          'menunggu pemeriksaan admin. Belum lunas.';
    }
    if (_isQris) return 'Pembayaran $method: belum dibayar.';
    return 'Pembayaran $method: bayar langsung ke mitra '
        'setelah pekerjaan selesai.';
  }

  /// Tautan kelas di catatan, bila ada (T-10).
  String? get _classLink =>
      RegExp(r'https?://[^\s|]+').firstMatch(_booking.notes ?? '')?.group(0);

  bool get _showClassButton =>
      _classLink != null ||
      (_booking.notes ?? '').contains('Mode: Online');

  Future<void> _transition(String toStatus, {String? note}) async {
    setState(() {
      _loading = true;
      _error = null;
    });
    final result = await BookingRepository().transition(
      bookingId: _booking.id,
      toStatus: toStatus,
      note: note,
    );
    if (!mounted) return;
    setState(() => _loading = false);
    if (result.isFail) {
      setState(() => _error = SewaanErrorMessages.from(result.message));
      return;
    }
    setState(() => _booking = result.value!);
  }

  /// Tujuan navigasi untuk pesanan ini.
  ///
  /// Skema bookings menyimpan alamat dalam `address_snapshot` (teks),
  /// `address_id` (alamat tersimpan), dan pin `latitude`/`longitude`
  /// (migrasi 0021). Tujuan navigasi diutamakan pin bila ada
  /// (akurat), lalu alamat tertulis (di-URL-encode; Google Maps yang
  /// melakukan geocoding-nya). null bila tidak ada alamat maupun pin.
  /// (Komentar lama di sini keliru menyebut bookings tidak punya
  /// lat/lng dan tidak menyimpan address_id — diperbaiki Phase 36.)
  String? get _navigationDestination {
    final booking = _booking;
    if (booking.hasPin) {
      return '${booking.latitude},${booking.longitude}';
    }
    final address = booking.addressSnapshot.trim();
    return address.isEmpty ? null : address;
  }

  Uri _navigationUriFor(String destination) => Uri.parse(
    'https://www.google.com/maps/dir/?api=1&destination=${Uri.encodeComponent(destination)}',
  );

  Future<void> _openNavigation() async {
    final destination = _navigationDestination;
    if (destination == null) return;
    final uri = _navigationUriFor(destination);
    // externalApplication: buka di aplikasi Google Maps bila ada.
    // Bila tidak ada aplikasi yang menanganinya, fallback ke browser.
    if (await launchUrl(uri, mode: LaunchMode.externalApplication)) return;
    if (await launchUrl(uri, mode: LaunchMode.platformDefault)) return;
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Tidak dapat membuka Google Maps.')),
    );
  }

  @override
  Widget build(BuildContext context) {
    final color = SewaanColors.forBookingStatus(_booking.status,
        brightness: Theme.of(context).brightness);
    return Scaffold(
      appBar: AppBar(title: Text(_booking.bookingCode)),
      // Phase 27: halaman BISA digulir. Dulu Column biasa tanpa scroll
      // + Spacer() di bawah — di HP layar kecil isinya lebih tinggi
      // dari viewport, tombol "Batalkan Pesanan" terdorong keluar
      // layar dan tidak bisa dicapai sama sekali. Sekarang
      // SingleChildScrollView dengan padding bawah yang cukup;
      // Spacer diganti jarak tetap (Spacer tidak valid di dalam
      // scroll view tak berbatas).
      body: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 20, 20, 28),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
              decoration: BoxDecoration(
                color: color.withOpacity(0.12),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Text(
                _booking.statusLabel,
                style: TextStyle(
                  color: color,
                  fontWeight: FontWeight.bold,
                  fontSize: 17,
                ),
              ),
            ),
            const SizedBox(height: 16),
            Text('Alamat: ${_booking.addressSnapshot}'),
            const SizedBox(height: 8),
            Text('Total: ${formatRupiah(_booking.totalPrice)}'),
            Text('Jumlah: ${_booking.quantity}'),
            const SizedBox(height: 8),
            Text('Jadwal: ${formatJadwalIndonesia(_booking.scheduledAt)}'),
            const SizedBox(height: 12),
            if (_paymentLoading)
              const Text('Memuat status pembayaran\u2026')
            else if (_paymentError)
              Row(
                children: [
                  const Expanded(
                    child: Text('Status pembayaran belum bisa dimuat.'),
                  ),
                  TextButton(
                    onPressed: _loadPayment,
                    child: const Text('Coba Lagi'),
                  ),
                ],
              )
            else ...[
              Text(
                _paymentStatusText,
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
              if (_canPayQris) ...[
                const SizedBox(height: 8),
                SizedBox(
                  width: double.infinity,
                  height: 52,
                  child: FilledButton.icon(
                    onPressed: () async {
                      await Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (_) =>
                              QrisPaymentPage(booking: _booking),
                        ),
                      );
                      if (mounted) _loadPayment();
                    },
                    icon: const Icon(Icons.qr_code_2),
                    label: const Text(
                      'Bayar QRIS',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ),
              ],
            ],
            if (_booking.paymentMethod == 'cash' &&
                _booking.status == 'completed') ...[
              const SizedBox(height: 12),
              CashConfirmationSection(bookingId: _booking.id, isPartner: false),
            ],
            const SizedBox(height: 16),
            BookingTimeline(
              bookingId: _booking.id,
              currentStatus: _booking.status,
            ),
            const SizedBox(height: 16),
            LiveTrackingSection(
              bookingId: _booking.id,
              status: _booking.status,
              homeLatitude: _booking.latitude,
              homeLongitude: _booking.longitude,
            ),
            // Patokan rumah + Navigasi (khusus MITRA, di bawah peta).
            if (AppFlavorConfig.isPartner &&
                (_booking.landmark?.trim().isNotEmpty ?? false))
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(20),
                decoration: BoxDecoration(
                  color: const Color(0xFFDFF5E6),
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(
                    color: const Color(0xFF9ED8B0),
                    width: 1.5,
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'PATOKAN RUMAH',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                        color: Color(0xFF14532D),
                        letterSpacing: 0.5,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      _booking.landmark!.trim(),
                      style: const TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.w700,
                        height: 1.35,
                        color: Color(0xFF14532D),
                      ),
                    ),
                    const SizedBox(height: 12),
                    Text(
                      'Alamat: ${_booking.addressSnapshot}',
                      style: const TextStyle(
                        fontSize: 15,
                        height: 1.4,
                        color: Color(0xFF14532D),
                      ),
                    ),
                  ],
                ),
              ),
            if (AppFlavorConfig.isPartner &&
                _navigationDestination != null) ...[
              const SizedBox(height: 16),
              SizedBox(
                width: double.infinity,
                height: 56,
                child: FilledButton.icon(
                  onPressed: _openNavigation,
                  icon: const Icon(Icons.navigation),
                  label: const Text(
                    'Navigasi - Buka di Google Maps',
                    style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
                  ),
                ),
              ),
              const SizedBox(height: 16),
            ],
            if (_booking.status == 'completed')
              const Padding(
                padding: EdgeInsets.fromLTRB(16, 8, 16, 0),
                child: Text(
                  'Pesanan selesai. Terima kasih sudah pesan di SEWAAN.',
                  style: TextStyle(fontWeight: FontWeight.bold),
                ),
              ),
            if (_showClassButton) ...[
              const SizedBox(height: 16),
              SizedBox(
                width: double.infinity,
                height: 52,
                child: FilledButton.icon(
                  onPressed: () async {
                    final link = _classLink;
                    if (link == null) {
                    if (!context.mounted) return;
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                        content: Text(
                          'Tautan kelas belum ditempel guru. '
                          'Minta lewat chat pesanan.',
                        ),
                      ),
                    );
                    return;
                  }
                    await launchUrl(
                      Uri.parse(link),
                      mode: LaunchMode.externalApplication,
                    );
                  },
                  icon: const Icon(Icons.video_call),
                  label: const Text('Gabung Kelas (Zoom/Meet)'),
                ),
              ),
            ],
            const SizedBox(height: 16),
            BookingActions(booking: _booking),
            // Tombol Butuh Bantuan (Phase 11): satu ketukan membuka Chat
            // Bantuan ke admin. Hanya di pesanan AKTIF; pesanan selesai
            // atau batal memakai Pengaduan. Rute mengikuti peran:
            // pelanggan -> /customer/chat/bantuan, mitra ->
            // /partner/chat/bantuan (thread support_partner, migrasi 0019).
            if (shouldShowHelpButton(_booking.status)) ...[
              const SizedBox(height: 16),
              SizedBox(
                width: double.infinity,
                height: 52,
                child: OutlinedButton.icon(
                  onPressed: () => context.push(
                    helpChatRouteFor(isPartner: AppFlavorConfig.isPartner),
                  ),
                  icon: const Icon(Icons.support_agent),
                  label: const Text(
                    'Butuh Bantuan',
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
                  ),
                ),
              ),
            ],
            if (_error != null) ...[
              const SizedBox(height: 16),
              Text(_error!, style: const TextStyle(color: Colors.red)),
            ],
            const SizedBox(height: 24),
            // Tombol aksi tampil sesuai status + peran (Phase 8 melengkapi).
            if (_booking.status == 'completed') ...[
              SizedBox(
                width: double.infinity,
                height: 52,
                child: OutlinedButton.icon(
                  onPressed: () => Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => ReceiptPage(booking: _booking),
                    ),
                  ),
                  icon: const Icon(Icons.receipt_long),
                  label: const Text(
                    'Lihat Struk',
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
                  ),
                ),
              ),
              const SizedBox(height: 16),
            ],
            if (_booking.status == 'pending' || _booking.status == 'accepted')
              PrimaryButton(
                label: 'Batalkan Pesanan',
                onPressed: () async {
                  // Pembatalan beralasan (15 Des 2026): alasan wajib
                  // dipilih, tercatat untuk mitra + admin.
                  final reason = await askRejectReason(
                    context,
                    title: 'Batalkan pesanan',
                    description: 'Mitra diberi tahu alasan ini.',
                    categories: const [
                      'Jadwal berubah',
                      'Berubah pikiran',
                      'Salah pesan',
                      'Lainnya',
                    ],
                    fieldLabel: 'Keterangan tambahan (opsional)',
                    hint: 'cth: ada keperluan mendadak',
                    confirmLabel: 'Batalkan Pesanan',
                  );
                  if (reason == null) return;
                  await _transition('cancelled', note: reason);
                },
                isLoading: _loading,
              ),
          ],
        ),
      ),
    );
  }
}
