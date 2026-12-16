// SEWAAN MITRA - Partner wallet (Dompet Mitra).
// Earnings, order history and income from the SAME backend: bookings
// (partner_amount, commission_amount), payments and commissions.
// Penghasilan hanya pembayaran Lunas; tunai Lunas lewat
// konfirmasi dua pihak (0042). Tunai belum lunas tampil terpisah
// sebagai menunggu konfirmasi.
import 'package:flutter/material.dart';
import '../../core/money.dart';
import '../../core/result.dart';
import '../../data/repositories/partner_repository.dart';

class PartnerWalletPage extends StatefulWidget {
  const PartnerWalletPage({super.key});
  @override
  State<PartnerWalletPage> createState() => _PartnerWalletPageState();
}

class _PartnerWalletPageState extends State<PartnerWalletPage> {
  final _repo = PartnerRepository();
  late Future<Result<Map<String, dynamic>?>> _profile;
  @override
  void initState() {
    super.initState();
    _profile = _repo.myProfile();
  }
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Dompet Mitra')),
      body: FutureBuilder<Result<Map<String, dynamic>?>>(
        future: _profile,
        builder: (context, snap) {
          if (snap.connectionState == ConnectionState.waiting) {
            return const Center(child: CircularProgressIndicator());
          }
          final result = snap.data;
          if (result is Fail<Map<String, dynamic>?>) {
            return Center(child: Text(result.message));
          }
          final profile = (result as Ok<Map<String, dynamic>?>?)?.value;
          if (profile == null) {
            return const Center(
              child: Padding(
                padding: EdgeInsets.all(24),
                child: Text('Anda belum terdaftar sebagai mitra.'),
              ),
            );
          }
          return _wallet(profile['id'] as String);
        },
      ),
    );
  }
  Widget _wallet(String partnerId) {
    return FutureBuilder<List<Result>>(
      future: Future.wait([
        _repo.myBookings(partnerId),
        _repo.myPayments(partnerId),
        _repo.myCommissions(partnerId),
      ]),
      builder: (context, snap) {
        if (snap.connectionState == ConnectionState.waiting) {
          return const Center(child: CircularProgressIndicator());
        }
        final results = snap.data ?? [];
        final bookings = results.isNotEmpty &&
                results[0] is Ok<List<Map<String, dynamic>>>
            ? (results[0] as Ok<List<Map<String, dynamic>>>).value
            : <Map<String, dynamic>>[];
        final payments = results.length > 1 &&
                results[1] is Ok<List<Map<String, dynamic>>>
            ? (results[1] as Ok<List<Map<String, dynamic>>>).value
            : <Map<String, dynamic>>[];
        final commissions = results.length > 2 &&
                results[2] is Ok<List<Map<String, dynamic>>>
            ? (results[2] as Ok<List<Map<String, dynamic>>>).value
            : <Map<String, dynamic>>[];
        // Penghasilan hanya dari pembayaran Lunas (0042: tunai
        // masuk setelah konfirmasi dua pihak / tandai admin).
        final paidBookingIds = <String>{
          for (final p in payments)
            if (p['status'] == 'paid') p['booking_id'] as String,
        };
        var completedEarned = 0;
        var completedCount = 0;
        var cashEarned = 0;
        var cashWaiting = 0;
        var commissionTotal = 0;
        for (final b in bookings) {
          if (b['status'] == 'completed') {
            completedCount++;
            final amount = (b['partner_amount'] as num?)?.toInt() ?? 0;
            if (paidBookingIds.contains(b['id'])) {
              completedEarned += amount;
              commissionTotal +=
                  (b['commission_amount'] as num?)?.toInt() ?? 0;
              if (b['payment_method'] == 'cash') cashEarned += amount;
            } else if (b['payment_method'] == 'cash') {
              cashWaiting += amount;
            }
          }
        }
        final now = DateTime.now();
        int earnedSince(DateTime from) {
          var sum = 0;
          for (final b in bookings) {
            if (b['status'] != 'completed' ||
                !paidBookingIds.contains(b['id'])) {
              continue;
            }
            final at = DateTime.tryParse(
              (b['completed_at'] ?? b['created_at'] ?? '') as String,
            );
            if (at != null && !at.isBefore(from)) {
              sum += (b['partner_amount'] as num?)?.toInt() ?? 0;
            }
          }
          return sum;
        }

        final today = earnedSince(DateTime(now.year, now.month, now.day));
        final week = earnedSince(
          now.subtract(Duration(days: now.weekday - 1)),
        );
        final month = earnedSince(DateTime(now.year, now.month));
        return ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Card(
              color: const Color(0xFF006B4F),
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Statistik Pendapatan',
                      style: TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    Text(
                      'Hari ini: ${formatRupiah(today)}',
                      style: const TextStyle(color: Colors.white),
                    ),
                    Text(
                      'Minggu ini: ${formatRupiah(week)}',
                      style: const TextStyle(color: Colors.white),
                    ),
                    Text(
                      'Bulan ini: ${formatRupiah(month)}',
                      style: const TextStyle(color: Colors.white),
                    ),
                    Text(
                      'Total: ${formatRupiah(completedEarned)} '
                      '• $completedCount pesanan selesai',
                      style: const TextStyle(color: Colors.white),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 12),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Penghasilan (pesanan selesai)',
                        style: Theme.of(context).textTheme.bodySmall),
                    Text(formatRupiah(completedEarned),
                        style: Theme.of(context).textTheme.headlineSmall),
                    const SizedBox(height: 8),
                    Text('$completedCount pesanan selesai'),
                    Text('Tunai Lunas: ${formatRupiah(cashEarned)}'),
                    if (cashWaiting > 0)
                      Text(
                        'Tunai menunggu konfirmasi: '
                        '${formatRupiah(cashWaiting)} — buka detail '
                        'pesanan untuk mengonfirmasi.',
                      ),
                    Text('Komisi platform: ${formatRupiah(commissionTotal)}'),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 16),
            Text('Riwayat pesanan',
                style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 8),
            if (bookings.isEmpty)
              const Card(
                child: Padding(
                  padding: EdgeInsets.all(16),
                  child: Text(
                    'Belum ada pesanan, jadi belum ada pemasukan. Pesanan yang selesai akan muncul di sini beserta bagian Anda (partner_amount) dan komisinya.',
                  ),
                ),
              )
            else
              for (final b in bookings)
                Card(
                  child: ListTile(
                    title: Text((b['booking_code'] as String?) ?? '-'),
                    subtitle: Text(
                      '${b['status'] ?? '-'} - ${formatRupiah((b['total_price'] as num?)?.toInt() ?? 0)}',
                    ),
                    trailing: Text(
                      formatRupiah((b['partner_amount'] as num?)?.toInt() ?? 0),
                      style: Theme.of(context).textTheme.titleSmall,
                    ),
                  ),
                ),
            const SizedBox(height: 16),
            Text('Pembayaran',
                style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 8),
            if (payments.isEmpty)
              const Card(
                child: Padding(
                  padding: EdgeInsets.all(16),
                  child: Text('Belum ada catatan pembayaran.'),
                ),
              )
            else
              for (final p in payments)
                Card(
                  child: ListTile(
                    title: Text('${p['method'] ?? '-'} - ${p['status'] ?? '-'}'),
                    subtitle: Text('Dibayar: ${p['paid_at'] ?? '-'}'),
                    trailing: Text(
                      formatRupiah((p['amount'] as num?)?.toInt() ?? 0),
                    ),
                  ),
                ),
            const SizedBox(height: 16),
            Text('Komisi', style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 8),
            if (commissions.isEmpty)
              const Card(
                child: Padding(
                  padding: EdgeInsets.all(16),
                  child: Text('Belum ada catatan komisi.'),
                ),
              )
            else
              for (final c in commissions)
                Card(
                  child: ListTile(
                    title: Text("Komisi ${c['rate'] ?? ''} - ${c['status'] ?? '-'}"),
                    trailing: Text(
                      formatRupiah((c['amount'] as num?)?.toInt() ?? 0),
                    ),
                  ),
                ),
          ],
        );
      },
    );
  }
}
