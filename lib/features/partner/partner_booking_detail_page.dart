// SEWAAN MITRA — Detail pesanan untuk mitra (Phase 12).
//
// Perbaikan bug: ketuk "Detail" di kartu pesanan mitra dan baris Jadwal
// Hari Ini dulu mendorong rute yang tidak ada (/booking/:id,
// /pesanan/:id). Halaman ini dimuat lewat rute /partner/pesanan/:id dan
// memuat pesanan lewat PartnerRepository.getBookingById (filter
// partner_id), bukan lewat getBookingById pelanggan.
//
// Berbeda dengan BookingDetailPage (pelanggan), halaman ini TIDAK
// menampilkan BookingActions, tombol "Batalkan Pesanan" pelanggan, dan
// LiveTrackingSection — semuanya khusus pelanggan.

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:latlong2/latlong.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../app/theme.dart';
import '../../core/date_format.dart';
import '../../core/money.dart';
import '../../core/partner_order_notifier.dart';
import '../../core/result.dart';
import '../../core/sewa_label.dart';
import '../../data/models/booking.dart';
import '../../data/repositories/partner_repository.dart';
import '../../widgets/customer_info_card.dart';
import '../../widgets/loading.dart';
import '../booking/accept_gate.dart';
import '../booking/booking_location.dart';
import '../booking/booking_timeline.dart';
import '../booking/cash_confirmation_section.dart';
import '../booking/completion_page.dart';
import '../booking/receipt_page.dart';
import '../booking/order_help.dart';
import '../chat/chat_service.dart';
import 'accept_gate_check.dart';
import 'partner_chat_button.dart';
import 'reject_reason.dart';
import '../maps/sewaan_map.dart';
import 'partner_orders_page.dart';
import 'partner_today_schedule.dart';

/// Rute detail pesanan mitra. Satu-satunya rute detail yang benar untuk
/// mitra; jangan pernah mengembalikan '/booking/...' atau '/pesanan/...'.
String partnerBookingDetailRoute(String bookingId) =>
    '/partner/pesanan/$bookingId';

/// Pemeriksaan ganda sebelum render: pesanan hanya boleh dibuka bila
/// partner_id-nya sama dengan mitra yang login.
bool isOwnPartnerBooking(Booking booking, String partnerId) =>
    booking.partnerId == partnerId;

class _Loaded {
  const _Loaded({
    required this.booking,
    required this.customerName,
    required this.serviceName,
    required this.hasPaymentRow,
    required this.paymentClaimedAt,
    this.completedCount,
    this.infoFailed = false,
  });
  final Booking booking;
  final String customerName;
  final String serviceName;

  /// Phase 17 (gate Terima): ada baris payments untuk pesanan ini?
  final bool hasPaymentRow;

  /// Phase 17: waktu pelanggan mengklaim sudah bayar (null = belum).
  final DateTime? paymentClaimedAt;

  /// Phase 32 (Info Pelanggan): jumlah pesanan SELESAI pelanggan di
  /// seluruh SEWAAN (null = belum dimuat / gagal). [infoFailed] true
  /// bila RPC gagal (mis. migrasi 0029 belum di-push) — kartu
  /// menampilkan "belum bisa dimuat", bukan angka palsu.
  final int? completedCount;
  final bool infoFailed;
}

class PartnerBookingDetailPage extends StatefulWidget {
  const PartnerBookingDetailPage({required this.bookingId, super.key});

  final String bookingId;

  @override
  State<PartnerBookingDetailPage> createState() =>
      _PartnerBookingDetailPageState();
}

class _PartnerBookingDetailPageState extends State<PartnerBookingDetailPage> {
  final _repo = PartnerRepository();
  late Future<_Loaded> _future;
  String? _busyAction;
  bool _openingChat = false;

  @override
  void initState() {
    super.initState();
    _future = _load();
  }

  Future<_Loaded> _load() async {
    final profile = await _repo.myProfile();
    if (!profile.isOk || profile.value == null) {
      throw Exception(profile.message ?? 'Profil mitra tidak ditemukan.');
    }
    final partnerId = profile.value!['id'] as String;
    final result = await _repo.getBookingById(widget.bookingId, partnerId);
    switch (result) {
      case Ok(:final value):
        if (!isOwnPartnerBooking(value, partnerId)) {
          throw Exception('Pesanan tidak ditemukan.');
        }
        final names = await _repo.bookedCustomerNames([value.customerId]);
        final customerName = customerDisplayName(
          names.isOk ? names.value![value.customerId] : null,
        );
        var serviceName = 'Layanan';
        final services = await _repo.myServices(partnerId);
        if (services.isOk) {
          for (final row in services.value ?? <Map<String, dynamic>>[]) {
            if (row['id']?.toString() == value.partnerServiceId) {
              final service = row['services'];
              final name = service is Map<String, dynamic>
                  ? service['name']?.toString()
                  : null;
              if (name != null && name.isNotEmpty) serviceName = name;
              break;
            }
          }
        }
        // Phase 17 (gate Terima): status klaim pembayaran non-tunai.
        // Gagal memuat klaim tidak memblokir di UI — database tetap
        // menegakkan gate; di sini _Loaded cukup membawa "tidak tahu".
        final claims = await _repo.paymentClaims([value.id]);
        final claimMap = claims.isOk ? claims.value ?? {} : {};
        // Phase 32 (Info Pelanggan): jumlah pesanan selesai pelanggan
        // di seluruh SEWAAN. Gagal (mis. migrasi 0029 belum di-push)
        // tidak memblokir halaman — kartu menampilkan "belum bisa
        // dimuat", bukan angka palsu.
        final countResult = await _repo.customerCompletedOrdersCount(
          value.customerId,
        );
        return _Loaded(
          booking: value,
          customerName: customerName,
          serviceName: serviceName,
          hasPaymentRow: claimMap.containsKey(value.id),
          paymentClaimedAt: claimMap[value.id],
          completedCount: countResult.isOk ? countResult.value : null,
          infoFailed: !countResult.isOk,
        );
      case Fail(:final message):
        throw Exception(message);
    }
  }

  void _reload() {
    setState(() {
      _future = _load();
    });
  }

  Future<void> _transition(
    String toStatus, {
    String? note,
    String? partnerId,
    bool wasPending = false,
  }) async {
    if (_busyAction != null) return;
    setState(() => _busyAction = toStatus);
    // Gerbang bersama fail-closed sebelum Terima (build 68).
    if (toStatus == 'accepted') {
      final gateMessage = await checkPartnerAcceptGate(
        partnerId: partnerId,
      );
      if (!mounted) return;
      if (gateMessage != null) {
        setState(() => _busyAction = null);
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(gateMessage)));
        return;
      }
    }
    final r = await _repo.transitionBooking(
      bookingId: widget.bookingId,
      toStatus: toStatus,
      note: transitionNote(toStatus: toStatus, reason: note),
    );
    if (!mounted) return;
    if (r is Fail<void>) {
      setState(() => _busyAction = null);
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(r.message)));
      return;
    }
    // Notifikasi berhenti permanen setelah mitra memilih.
    if (toStatus == 'accepted' ||
        toStatus == 'rejected' ||
        toStatus == 'cancelled') {
      await PartnerOrderNotifier.instance.cancelNewOrder(widget.bookingId);
    }
    var extra = '';
    if (wasPending && (toStatus == 'rejected' || toStatus == 'cancelled')) {
      extra = ' ${await reassignAfterReject(widget.bookingId)}';
    }
    if (!mounted) return;
    setState(() => _busyAction = null);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          (toStatus == 'completed'
                  ? 'Pesanan selesai. Terima kasih!'
                  : 'Status pesanan diubah menjadi '
                        '${bookingStatusLabels[toStatus] ?? toStatus}') +
              extra,
        ),
      ),
    );
    _reload();
  }

  /// Tujuan navigasi untuk pesanan ini: koordinat pin bila pelanggan
  /// menandainya di checkout (migrasi 0021 — lebih akurat daripada
  /// alamat tertulis), alamat tertulis bila tidak ada pin.
  /// null bila tidak ada alamat.
  String? _navigationDestination(Booking booking) => navigationDestination(
    latitude: booking.latitude,
    longitude: booking.longitude,
    address: booking.addressSnapshot,
  );

  Future<void> _openNavigation(Booking booking) async {
    final destination = _navigationDestination(booking);
    if (destination == null) return;
    final uri = Uri.parse(
      'https://www.google.com/maps/dir/?api=1&destination=${Uri.encodeComponent(destination)}',
    );
    // externalApplication: buka di aplikasi Google Maps bila ada.
    // Bila tidak ada aplikasi yang menanganinya, fallback ke browser.
    if (await launchUrl(uri, mode: LaunchMode.externalApplication)) return;
    if (await launchUrl(uri, mode: LaunchMode.platformDefault)) return;
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Tidak dapat membuka Google Maps.')),
    );
  }

  /// Tolak wajib alasan (transition_booking menolak p_note kosong).
  /// Tanyakan alasannya dulu lewat dialog bersama (reject_reason.dart);
  /// alasan ini yang diterima pelanggan di notifikasi penolakan.
  /// Batal di dialog = tidak ada transisi.
  Future<void> _reject() async {
    final reason = await askRejectReason(
      context,
      categories: partnerCancelReasons,
      allowRescheduleProposal: true,
      fieldLabel: 'Keterangan tambahan (opsional)',
      hint: 'cth: ada pesanan lain di jam yang sama',
    );
    if (reason == null || !mounted) return;
    await _transition('rejected', note: reason, wasPending: true);
  }

  /// Pembatalan beralasan (15 Des 2026): mitra boleh membatalkan
  /// pesanan yang sudah diterima, wajib alasan terkunci. Bentrok
  /// terbukti sistem = tanpa sanksi; tidak terbukti ditinjau admin.
  Future<void> _cancel() async {
    final reason = await askRejectReason(
      context,
      title: 'Batalkan pesanan',
      description:
          'Pelanggan diberi tahu alasan ini. Alasan jadwal bentrok '
          'diperiksa sistem: terbukti bentrok tidak kena sanksi, '
          'tidak terbukti ditinjau admin.',
      categories: partnerCancelReasons,
      allowRescheduleProposal: true,
      fieldLabel: 'Keterangan tambahan (opsional)',
      hint: 'cth: ada pesanan lain di jam yang sama',
      confirmLabel: 'Batalkan Pesanan',
    );
    if (reason == null || !mounted) return;
    await _transition('cancelled', note: reason);
  }

  /// Selesai wajib bukti (15 Des 2026): foto sebelum/sesudah +
  /// tanda tangan serah terima, ditegakkan juga di server.
  Future<void> _complete() async {
    final done = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => CompletionPage(bookingId: widget.bookingId),
      ),
    );
    if (done == true && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Pesanan selesai. Terima kasih!')),
      );
      _reload();
    }
  }

  /// Lampirkan bukti untuk pesanan yang sudah selesai (build 68).
  Future<void> _attachProof() async {
    final done = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) =>
            CompletionPage(bookingId: widget.bookingId, attachOnly: true),
      ),
    );
    if (done == true && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Bukti penyelesaian tersimpan.')),
      );
      _reload();
    }
  }

  /// Chat Pelanggan (perintah Riki 11 Des 2026 17:09 WIB): mitra
  /// memulai chat ke pelanggan dari detail pesanan — thread yang sama
  /// dengan "Chat Mitra" di sisi pelanggan. Nomor HP/WhatsApp tidak
  /// ditampilkan. Membuat thread baru butuh migrasi 0033 di cloud;
  /// kegagalan ditampilkan sebagai pesan ramah, bukan error mentah.
  Future<void> _openCustomerChat(Booking booking) async {
    if (_openingChat) return;
    setState(() => _openingChat = true);
    try {
      final conversationId =
          await ChatService.openCustomerConversationForBooking(booking.id);
      if (!mounted) return;
      context.push(partnerChatThreadRoute(conversationId));
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Chat pelanggan belum bisa dibuka. Coba lagi ya.'),
        ),
      );
    } finally {
      if (mounted) setState(() => _openingChat = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<_Loaded>(
      future: _future,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return const Scaffold(
            body: SewaanLoading(message: 'Memuat pesanan...'),
          );
        }
        if (snapshot.hasError || !snapshot.hasData) {
          final raw = snapshot.error?.toString() ?? '';
          final message = raw.startsWith('Exception: ')
              ? raw.substring('Exception: '.length)
              : 'Tidak bisa memuat pesanan.';
          return Scaffold(
            body: SewaanErrorView(message: message, onRetry: _reload),
          );
        }
        return _detailView(snapshot.data!);
      },
    );
  }

  Widget _detailView(_Loaded loaded) {
    final booking = loaded.booking;
    final color = SewaanColors.forBookingStatus(booking.status,
        brightness: Theme.of(context).brightness);
    final destination = _navigationDestination(booking);
    // Phase 17 (gate Terima): pesanan QRIS/transfer belum diklaim
    // pelanggan tidak bisa diterima mitra. Tunai tidak kena gate.
    final acceptBlocked =
        booking.status == 'pending' &&
        acceptBlockedByPayment(
          paymentMethod: booking.paymentMethod,
          hasPaymentRow: loaded.hasPaymentRow,
          transferClaimedAt: loaded.paymentClaimedAt,
        );
    return Scaffold(
      appBar: AppBar(title: Text(booking.bookingCode)),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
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
                booking.statusLabel,
                style: TextStyle(
                  color: color,
                  fontWeight: FontWeight.bold,
                  fontSize: 17,
                ),
              ),
            ),
            const SizedBox(height: 16),
            Text(
              loaded.customerName,
              style: Theme.of(context).textTheme.titleLarge,
            ),
            const SizedBox(height: 4),
            Text('Layanan: ${sewaLabel(loaded.serviceName)}'),
            const SizedBox(height: 8),
            Text('Alamat: ${booking.addressSnapshot}'),
            const SizedBox(height: 8),
            Text('Total: ${formatRupiah(booking.totalPrice)}'),
            Text('Jumlah: ${booking.quantity}'),
            Text('Bayar: ${labelMetodeBayar(booking.paymentMethod)}'),
            if (booking.paymentMethod == 'cash' &&
                booking.status == 'completed') ...[
              const SizedBox(height: 8),
              CashConfirmationSection(bookingId: booking.id, isPartner: true),
            ],
            if (booking.paymentMethod == 'qris' &&
                booking.status == 'completed')
              Text(
                booking.payoutAt == null
                    ? 'Pencairan: menunggu transfer admin ke '
                          'rekening pencairan Anda.'
                    : 'Pencairan: sudah cair '
                          '${formatJadwalIndonesia(booking.payoutAt!)}.',
              ),
            // Phase 17: status klaim pembayaran, supaya mitra tahu
            // kenapa Terima (belum) bisa ditekan.
            if (booking.paymentMethod != null &&
                booking.paymentMethod != 'cash')
              Text(
                loaded.paymentClaimedAt != null
                    ? 'Pelanggan sudah mengklaim bayar — pesanan bisa diterima.'
                    : 'Pelanggan belum mengklaim bayar.',
                style: TextStyle(
                  color: loaded.paymentClaimedAt != null
                      ? Theme.of(context).colorScheme.primary
                      : Theme.of(context).colorScheme.error,
                  fontWeight: FontWeight.w600,
                ),
              ),
            const SizedBox(height: 8),
            // Phase 32: Info Pelanggan (kuncian 9 Des 08:35 WIB) —
            // tampil SEBELUM tombol Terima/Tolak di bawah.
            CustomerInfoCard(
              customerName: loaded.customerName,
              completedCount: loaded.completedCount,
              hasError: loaded.infoFailed,
            ),
            const SizedBox(height: 8),
            Text('Jadwal: ${formatJadwalIndonesia(booking.scheduledAt)}'),
            const SizedBox(height: 16),
            BookingTimeline(
              bookingId: booking.id,
              currentStatus: booking.status,
            ),
            // Patokan rumah (di bawah timeline, di atas Navigasi).
            if (booking.landmark?.trim().isNotEmpty ?? false) ...[
              const SizedBox(height: 16),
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
                      booking.landmark!.trim(),
                      style: const TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.w700,
                        height: 1.35,
                        color: Color(0xFF14532D),
                      ),
                    ),
                    const SizedBox(height: 12),
                    Text(
                      'Alamat: ${booking.addressSnapshot}',
                      style: const TextStyle(
                        fontSize: 15,
                        height: 1.4,
                        color: Color(0xFF14532D),
                      ),
                    ),
                  ],
                ),
              ),
            ],
            // Foto depan rumah (Phase 21, migrasi 0025): hanya untuk
            // mitra pemilik pesanan ini. Ketuk untuk melihat besar.
            if (booking.housePhotoUrl?.trim().isNotEmpty ?? false) ...[
              const SizedBox(height: 16),
              Text(
                'Foto Depan Rumah',
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(height: 8),
              GestureDetector(
                onTap: () => showDialog(
                  context: context,
                  builder: (_) => Dialog(
                    insetPadding: const EdgeInsets.all(16),
                    child: InteractiveViewer(
                      child: Image.network(
                        booking.housePhotoUrl!.trim(),
                        errorBuilder: (_, _, _) => const Padding(
                          padding: EdgeInsets.all(24),
                          child: Text(
                            'Foto tidak bisa dimuat. Cek koneksi lalu buka lagi.',
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(12),
                  child: Image.network(
                    booking.housePhotoUrl!.trim(),
                    height: 200,
                    width: double.infinity,
                    fit: BoxFit.cover,
                    loadingBuilder: (context, child, progress) {
                      if (progress == null) return child;
                      return const SizedBox(
                        height: 200,
                        child: Center(child: CircularProgressIndicator()),
                      );
                    },
                    errorBuilder: (_, _, _) => const SizedBox(
                      height: 200,
                      child: Center(
                        child: Text(
                          'Foto tidak bisa dimuat. Cek koneksi lalu buka lagi.',
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 4),
              Text(
                'Ketuk foto untuk melihat lebih besar.',
                style: TextStyle(
                  fontSize: 12,
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
            ],
            // Pin lokasi rumah (Phase 15, migrasi 0021): peta kecil
            // hanya untuk mitra pemilik pesanan ini. Bila pelanggan
            // tidak menandai pin, bagian ini tidak tampil. Label jelas
            // (Phase 37): pin ditandai pelanggan — alamat tertulis +
            // patokan tetap penunjuk utama; ragu, konfirmasi via chat.
            if (booking.hasPin) ...[
              const SizedBox(height: 16),
              Text(
                'Pin ditandai pelanggan',
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(height: 4),
              const Text(
                'Pin ini ditandai pelanggan saat memesan. Alamat '
                'tertulis dan patokan di atas adalah penunjuk utama — '
                'bila pin terasa tidak pas, konfirmasi lewat Chat '
                'Pelanggan sebelum berangkat.',
              ),
              const SizedBox(height: 8),
              SizedBox(
                height: 200,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(12),
                  child: SewaanMap(
                    center: LatLng(booking.latitude!, booking.longitude!),
                    markers: [
                      homeMarker(
                        point: LatLng(booking.latitude!, booking.longitude!),
                        label: 'Rumah pelanggan',
                      ),
                    ],
                  ),
                ),
              ),
            ],
            if (destination != null) ...[
              const SizedBox(height: 16),
              SizedBox(
                width: double.infinity,
                height: 56,
                child: FilledButton.icon(
                  onPressed: () => _openNavigation(booking),
                  icon: const Icon(Icons.navigation),
                  label: const Text(
                    'Navigasi - Buka di Google Maps',
                    style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
                  ),
                ),
              ),
            ],
            // Tombol Chat Pelanggan (perintah Riki 11 Des 2026):
            // mitra memulai chat dari detail pesanan aktif — untuk
            // konfirmasi sebelum berangkat (aturan anti-pesanan-palsu).
            // Warna dari tema (kontras aman terang + gelap).
            if (shouldShowChatCustomerButton(booking.status)) ...[
              const SizedBox(height: 16),
              SizedBox(
                width: double.infinity,
                height: 52,
                child: OutlinedButton.icon(
                  onPressed: _openingChat
                      ? null
                      : () => _openCustomerChat(booking),
                  icon: const Icon(Icons.chat),
                  label: Text(
                    _openingChat ? 'Membuka chat...' : 'Chat Pelanggan',
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
            ],
            // Tombol Butuh Bantuan (Phase 11): satu ketukan membuka Chat
            // Bantuan ke admin. Hanya di pesanan AKTIF.
            if (shouldShowHelpButton(booking.status)) ...[
              const SizedBox(height: 16),
              SizedBox(
                width: double.infinity,
                height: 52,
                child: OutlinedButton.icon(
                  onPressed: () =>
                      context.push(helpChatRouteFor(isPartner: true)),
                  icon: const Icon(Icons.support_agent),
                  label: const Text(
                    'Butuh Bantuan',
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
                  ),
                ),
              ),
            ],
            const SizedBox(height: 16),
            // Phase 17: penjelasan gate Terima — tombol Terima nonaktif
            // sampai pelanggan mengklaim sudah bayar.
            if (acceptBlocked) ...[
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: Theme.of(context).colorScheme.secondaryContainer,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: Theme.of(context).colorScheme.outline,
                  ),
                ),
                child: Text(
                  acceptBlockedMessage,
                  style: TextStyle(
                    fontWeight: FontWeight.w600,
                    color:
                        Theme.of(context).colorScheme.onSecondaryContainer,
                  ),
                ),
              ),
              const SizedBox(height: 12),
            ],
            if (_busyAction != null)
              const LinearProgressIndicator()
            else
              Wrap(
                spacing: 8,
                children: [
                  if (booking.status == 'pending') ...[
                    FilledButton(
                      onPressed: acceptBlocked
                          ? null
                          : () => _transition(
                                'accepted',
                                partnerId: booking.partnerId,
                              ),
                      child: const Text('Terima'),
                    ),
                    OutlinedButton(
                      onPressed: () => _reject(),
                      child: const Text('Tolak'),
                    ),
                  ],
                  if (booking.status == 'accepted') ...[
                    FilledButton(
                      onPressed: () => _transition('on_the_way'),
                      child: const Text('Berangkat'),
                    ),
                    OutlinedButton(
                      onPressed: () => _cancel(),
                      child: const Text('Batalkan'),
                    ),
                  ],
                  if (booking.status == 'on_the_way') ...[
                    FilledButton(
                      onPressed: () => _transition('in_progress'),
                      child: const Text('Mulai kerja'),
                    ),
                    OutlinedButton(
                      onPressed: () => _cancel(),
                      child: const Text('Batalkan'),
                    ),
                  ],
                  if (booking.status == 'in_progress')
                    FilledButton(
                      onPressed: () => _complete(),
                      child: const Text('Selesai'),
                    ),
                  if (booking.status == 'completed') ...[
                    FilledButton.icon(
                      onPressed: _attachProof,
                      icon: const Icon(Icons.attach_file),
                      label: const Text('Lampirkan Bukti Penyelesaian'),
                    ),
                    OutlinedButton.icon(
                      onPressed: () => Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (_) => ReceiptPage(booking: booking),
                        ),
                      ),
                      icon: const Icon(Icons.receipt_long),
                      label: const Text('Lihat Struk'),
                    ),
                  ],
                ],
              ),
          ],
        ),
      ),
    );
  }
}
