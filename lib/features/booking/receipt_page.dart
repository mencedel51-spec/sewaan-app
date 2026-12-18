// SEWAAN — Struk digital (tugas 4 ronde 15 Des 2026).
//
// Tombol "Lihat Struk" di detail pesanan setelah selesai. Isi:
// nomor pesanan, tanggal, mitra + layanan, rincian harga, cara
// bayar, Lunas/Belum Lunas (payments.status), lencana Garansi
// 7 hari. Bisa dibagikan lewat WhatsApp dan disalin (disimpan).
// Tanpa skema baru: semua data sudah ada + RLS payments mengizinkan
// kedua pihak membaca.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../app/theme.dart';
import '../../core/date_format.dart';
import '../../core/money.dart';
import '../../core/supabase_client.dart';
import '../../data/models/booking.dart';

/// Teks struk (murni, teruji) — dipakai tampilan, WA, dan salin.
String receiptText({
  required Booking booking,
  required String partnerName,
  required String serviceName,
  required bool isPaid,
  DateTime? paidAt,
  bool paymentLoadFailed = false,
}) {
  final tanggal = booking.completedAt ?? booking.scheduledAt;
  final lines = <String>[
    'STRUK SEWAAN',
    'Satu aplikasi, semua kebutuhan.',
    '--------------------------------',
    'No. Pesanan : ${booking.bookingCode}',
    'Tanggal     : ${formatJadwalIndonesia(tanggal)}',
    'Mitra       : $partnerName',
    'Layanan     : $serviceName',
    'Jumlah      : ${booking.quantity}',
    '--------------------------------',
    'Harga layanan : ${formatRupiah(booking.servicePrice)}',
    if (booking.serviceFee > 0)
      'Biaya layanan : ${formatRupiah(booking.serviceFee)}',
    'TOTAL         : ${formatRupiah(booking.totalPrice)}',
    'Cara bayar    : ${labelMetodeBayar(booking.paymentMethod)}',
    'Status        : ${paymentLoadFailed ? 'BELUM BISA DIMUAT' : isPaid ? 'LUNAS' : 'BELUM LUNAS'}'
        '${isPaid && paidAt != null ? ' • ${formatJadwalIndonesia(paidAt)}' : ''}',
    '--------------------------------',
    'Garansi 7 hari: hasil kerja bermasalah? Laporkan lewat '
        'Pengaduan di aplikasi, mitra wajib memperbaiki gratis.',
    'Terima kasih sudah pesan di SEWAAN.',
  ];
  return lines.join('\n');
}

class ReceiptData {
  const ReceiptData({
    required this.partnerName,
    required this.serviceName,
    required this.isPaid,
    this.paidAt,

    /// Query pembayaran gagal: status TIDAK boleh ditampilkan
    /// sebagai BELUM LUNAS (S-09).
    this.paymentLoadFailed = false,
  });

  final String partnerName;
  final String serviceName;
  final bool isPaid;
  final DateTime? paidAt;
  final bool paymentLoadFailed;
}

Future<ReceiptData> loadReceiptData(Booking booking) async {
  var partnerName = 'Mitra SEWAAN';
  var serviceName = 'Layanan';
  var isPaid = false;
  var paymentLoadFailed = false;
  DateTime? paidAt;
  final client = SewaanSupabase.client;
  try {
    final payment = await client
        .from('payments')
        .select('status, paid_at')
        .eq('booking_id', booking.id)
        .order('created_at')
        .limit(1)
        .maybeSingle();
    isPaid = payment?['status'] == 'paid';
    final rawPaidAt = payment?['paid_at'] as String?;
    paidAt = rawPaidAt == null ? null : DateTime.tryParse(rawPaidAt);
  } catch (_) {
    paymentLoadFailed = true;
  }
  try {
    final partner = await client
        .from('partner_profiles_public')
        .select('display_name')
        .eq('id', booking.partnerId)
        .maybeSingle();
    final name = partner?['display_name'] as String?;
    if (name != null && name.isNotEmpty) partnerName = name;
  } catch (_) {}
  try {
    final offer = await client
        .from('partner_services')
        .select('services(name)')
        .eq('id', booking.partnerServiceId)
        .maybeSingle();
    final service = offer?['services'];
    if (service is Map && service['name'] is String) {
      serviceName = service['name'] as String;
    }
  } catch (_) {}
  return ReceiptData(
    partnerName: partnerName,
    serviceName: serviceName,
    isPaid: isPaid,
    paidAt: paidAt,
    paymentLoadFailed: paymentLoadFailed,
  );
}

class ReceiptPage extends StatefulWidget {
  const ReceiptPage({required this.booking, super.key});

  final Booking booking;

  @override
  State<ReceiptPage> createState() => _ReceiptPageState();
}

class _ReceiptPageState extends State<ReceiptPage> {
  late Future<ReceiptData> _future;

  Booking get booking => widget.booking;

  @override
  void initState() {
    super.initState();
    _future = loadReceiptData(booking);
  }

  void _retry() {
    final future = loadReceiptData(booking);
    setState(() => _future = future);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Struk Digital')),
      body: FutureBuilder<ReceiptData>(
        future: _future,
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) {
            return const Center(child: CircularProgressIndicator());
          }
          final data =
              snapshot.data ??
              const ReceiptData(
                partnerName: 'Mitra SEWAAN',
                serviceName: 'Layanan',
                isPaid: false,
              );
          final text = receiptText(
            booking: booking,
            partnerName: data.partnerName,
            serviceName: data.serviceName,
            isPaid: data.isPaid,
            paidAt: data.paidAt,
            paymentLoadFailed: data.paymentLoadFailed,
          );
          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(20),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'STRUK SEWAAN',
                        style: TextStyle(
                          fontSize: 20,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const Text('Satu aplikasi, semua kebutuhan.'),
                      const Divider(height: 32),
                      _row('No. Pesanan', booking.bookingCode),
                      _row(
                        'Tanggal',
                        formatJadwalIndonesia(
                          booking.completedAt ?? booking.scheduledAt,
                        ),
                      ),
                      _row('Mitra', data.partnerName),
                      _row('Layanan', data.serviceName),
                      _row('Jumlah', '${booking.quantity}'),
                      const Divider(height: 32),
                      _row('Harga layanan', formatRupiah(booking.servicePrice)),
                      if (booking.serviceFee > 0)
                        _row('Biaya layanan', formatRupiah(booking.serviceFee)),
                      _row(
                        'TOTAL',
                        formatRupiah(booking.totalPrice),
                        bold: true,
                      ),
                      _row(
                        'Cara bayar',
                        labelMetodeBayar(booking.paymentMethod),
                      ),
                      const SizedBox(height: 12),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 8,
                        ),
                        decoration: BoxDecoration(
                          color: data.isPaid
                              ? SewaanColors.mintLight
                              : const Color(0xFFFFF3E0),
                          borderRadius: BorderRadius.circular(999),
                          border: Border.all(
                            color: data.isPaid
                                ? SewaanColors.emerald
                                : SewaanColors.pendingOnLight,
                          ),
                        ),
                        child: Text(
                          data.paymentLoadFailed
                              ? 'STATUS PEMBAYARAN BELUM BISA DIMUAT'
                              : data.isPaid
                              ? 'LUNAS${data.paidAt != null ? ' • ${formatJadwalIndonesia(data.paidAt!)}' : ''}'
                              : 'BELUM LUNAS',
                          style: TextStyle(
                            fontWeight: FontWeight.w800,
                            color: data.isPaid
                                ? SewaanColors.emeraldDark
                                : SewaanColors.pendingOnLight,
                          ),
                        ),
                      ),
                      const SizedBox(height: 12),
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: const Color(0xFFE8F5EE),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: const Row(
                          children: [
                            Icon(
                              Icons.verified_user,
                              color: SewaanColors.emerald,
                            ),
                            SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                'Garansi 7 hari — hasil kerja bermasalah? '
                                'Laporkan lewat Pengaduan, mitra wajib '
                                'memperbaiki gratis.',
                                style: TextStyle(
                                  color: SewaanColors.onLight,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              if (data.paymentLoadFailed) ...[
                const SizedBox(height: 12),
                OutlinedButton.icon(
                  onPressed: _retry,
                  icon: const Icon(Icons.refresh),
                  label: const Text('Muat Ulang Status Pembayaran'),
                ),
              ],
              const SizedBox(height: 16),
              FilledButton.icon(
                onPressed: () async {
                  final uri = Uri.parse(
                    'https://wa.me/?text=${Uri.encodeComponent(text)}',
                  );
                  final ok = await launchUrl(
                    uri,
                    mode: LaunchMode.externalApplication,
                  );
                  if (!ok && context.mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                        content: Text('WhatsApp tidak bisa dibuka.'),
                      ),
                    );
                  }
                },
                icon: const Icon(Icons.chat),
                label: const Text('Bagikan ke WhatsApp'),
              ),
              const SizedBox(height: 12),
              OutlinedButton.icon(
                onPressed: () async {
                  await Clipboard.setData(ClipboardData(text: text));
                  if (context.mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                        content: Text('Struk disalin. Tempel untuk menyimpan.'),
                      ),
                    );
                  }
                },
                icon: const Icon(Icons.copy),
                label: const Text('Salin Struk (Simpan)'),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _row(String label, String value, {bool bold = false}) {
    final style = TextStyle(
      fontWeight: bold ? FontWeight.w800 : FontWeight.w500,
      fontSize: bold ? 17 : 15,
    );
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(width: 130, child: Text(label, style: style)),
          Expanded(child: Text(value, style: style)),
        ],
      ),
    );
  }
}
