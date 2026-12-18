// SEWAAN MITRA - Partner wallet (Dompet Mitra).
// Penghasilan hanya pembayaran Lunas; tunai Lunas lewat
// konfirmasi dua pihak (0042). Tunai belum lunas tampil terpisah
// sebagai menunggu konfirmasi. Angka hari/minggu/bulan/total
// dihitung dari sumber yang sama (semua pesanan selesai + lunas
// yang dimuat) supaya tidak saling bertentangan (build 68).
// Catatan: query komisi di repository memilih kolom yang tidak
// ada di tabel commissions, jadi halaman ini TIDAK bergantung
// padanya — biaya layanan dihitung dari bookings.commission_amount.
import 'package:flutter/material.dart';
import '../../core/money.dart';
import '../../core/result.dart';
import '../../data/repositories/partner_repository.dart';
import 'service_fee_deposit_section.dart';

const Map<String, String> _statusLabels = {
  'pending': 'Baru',
  'accepted': 'Diterima',
  'rejected': 'Ditolak',
  'cancelled': 'Dibatalkan',
  'on_the_way': 'Berangkat',
  'in_progress': 'Dikerjakan',
  'completed': 'Selesai',
  'disputed': 'Sengketa',
};

class PartnerWalletPage extends StatefulWidget {
  const PartnerWalletPage({super.key});
  @override
  State<PartnerWalletPage> createState() => _PartnerWalletPageState();
}

class _PartnerWalletPageState extends State<PartnerWalletPage> {
  final _repo = PartnerRepository();
  late Future<Result<Map<String, dynamic>?>> _profile;
  Future<List<Result>>? _walletFuture;
  String? _walletPartnerId;

  @override
  void initState() {
    super.initState();
    _profile = _repo.myProfile();
  }

  Future<List<Result>> _loadWallet(String partnerId) {
    return Future.wait<Result>([
      _repo.myBookings(partnerId),
      _repo.myPayments(partnerId),
    ]);
  }

  void _retryWallet(String partnerId) {
    setState(() {
      _walletFuture = _loadWallet(partnerId);
    });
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
            return _errorView(
              'Profil mitra belum bisa dimuat. ${result.message}',
              () => setState(() => _profile = _repo.myProfile()),
            );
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

  Widget _errorView(String message, VoidCallback onRetry) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(message, textAlign: TextAlign.center),
            const SizedBox(height: 12),
            FilledButton(onPressed: onRetry, child: const Text('Coba lagi')),
          ],
        ),
      ),
    );
  }

  Widget _wallet(String partnerId) {
    if (_walletFuture == null || _walletPartnerId != partnerId) {
      _walletPartnerId = partnerId;
      _walletFuture = _loadWallet(partnerId);
    }
    return FutureBuilder<List<Result>>(
      future: _walletFuture,
      builder: (context, snap) {
        if (snap.connectionState == ConnectionState.waiting) {
          return const Center(child: CircularProgressIndicator());
        }
        final results = snap.data ?? [];
        // Gagal muat TIDAK ditampilkan sebagai Rp0.
        if (results.length < 2 ||
            results[0] is! Ok<List<Map<String, dynamic>>> ||
            results[1] is! Ok<List<Map<String, dynamic>>>) {
          String? message;
          for (final r in results) {
            if (r is Fail) {
              message = r.message;
              break;
            }
          }
          return _errorView(
            'Dompet belum bisa dimuat. '
            '${message ?? 'Periksa koneksi Anda.'}',
            () => _retryWallet(partnerId),
          );
        }
        final bookings = (results[0] as Ok<List<Map<String, dynamic>>>).value;
        final payments = (results[1] as Ok<List<Map<String, dynamic>>>).value;
        // Penghasilan hanya dari pembayaran Lunas (0042: tunai
        // masuk setelah konfirmasi dua pihak / tandai admin).
        final paidBookingIds = <String>{
          for (final p in payments)
            if (p['status'] == 'paid') p['booking_id'] as String,
        };
        final now = DateTime.now();
        final startToday = DateTime(now.year, now.month, now.day);
        final startWeek = startToday.subtract(
          Duration(days: now.weekday - 1),
        );
        final startMonth = DateTime(now.year, now.month);
        var completedEarned = 0;
        var completedCount = 0;
        var cashEarned = 0;
        var cashWaiting = 0;
        var serviceFeeTotal = 0;
        var earnedToday = 0;
        var earnedWeek = 0;
        var earnedMonth = 0;
        for (final b in bookings) {
          if (b['status'] != 'completed') continue;
          completedCount++;
          final amount = (b['partner_amount'] as num?)?.toInt() ?? 0;
          if (paidBookingIds.contains(b['id'])) {
            completedEarned += amount;
            serviceFeeTotal +=
                (b['commission_amount'] as num?)?.toInt() ?? 0;
            if (b['payment_method'] == 'cash') cashEarned += amount;
            final at = DateTime.tryParse(
              (b['completed_at'] ?? b['created_at'] ?? '') as String,
            )?.toLocal();
            if (at != null) {
              if (!at.isBefore(startToday)) earnedToday += amount;
              if (!at.isBefore(startWeek)) earnedWeek += amount;
              if (!at.isBefore(startMonth)) earnedMonth += amount;
            }
          } else if (b['payment_method'] == 'cash') {
            cashWaiting += amount;
          }
        }
        return RefreshIndicator(
          onRefresh: () async => _retryWallet(partnerId),
          child: ListView(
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
                        'Statistik Pendapatan (selesai & lunas)',
                        style: TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      Text(
                        'Hari ini: ${formatRupiah(earnedToday)}',
                        style: const TextStyle(color: Colors.white),
                      ),
                      Text(
                        'Minggu ini: ${formatRupiah(earnedWeek)}',
                        style: const TextStyle(color: Colors.white),
                      ),
                      Text(
                        'Bulan ini: ${formatRupiah(earnedMonth)}',
                        style: const TextStyle(color: Colors.white),
                      ),
                      Text(
                        'Total: ${formatRupiah(completedEarned)} '
                        '• $completedCount pesanan selesai',
                        style: const TextStyle(color: Colors.white),
                      ),
                      const Text(
                        'Upahmu utuh tanpa potongan.',
                        style: TextStyle(color: Colors.white),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 12),
              // Tagihan setor biaya layanan tunai (0077): hanya
              // tampil bila ada yang belum setor/menunggu admin.
              const ServiceFeeDepositSection(),
              const SizedBox(height: 12),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Penghasilan lunas (pesanan selesai)',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                      Text(
                        formatRupiah(completedEarned),
                        style: Theme.of(context).textTheme.headlineSmall,
                      ),
                      const SizedBox(height: 8),
                      Text('$completedCount pesanan selesai'),
                      Text('Tunai lunas: ${formatRupiah(cashEarned)}'),
                      if (cashWaiting > 0)
                        Text(
                          'Tunai menunggu konfirmasi: '
                          '${formatRupiah(cashWaiting)} — buka detail '
                          'pesanan untuk mengonfirmasi.',
                        ),
                      // Angka nyata dari server ditampilkan jujur,
                      // hanya bila memang ada.
                      if (serviceFeeTotal > 0)
                        Text(
                          'Biaya layanan SEWAAN: '
                          '${formatRupiah(serviceFeeTotal)}',
                        ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 16),
              Text(
                'Riwayat pesanan (10 terakhir)',
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(height: 8),
              if (bookings.isEmpty)
                const Card(
                  child: Padding(
                    padding: EdgeInsets.all(16),
                    child: Text(
                      'Belum ada pesanan, jadi belum ada pemasukan. '
                      'Pesanan yang selesai dan lunas akan muncul di '
                      'sini sebagai penghasilan Anda.',
                    ),
                  ),
                )
              else
                for (final b in bookings.take(10))
                  Card(
                    child: ListTile(
                      title: Text((b['booking_code'] as String?) ?? '-'),
                      subtitle: Text(
                        '${_statusLabels[b['status']] ?? 'Status tidak dikenal'}'
                        ' - Total ${formatRupiah((b['total_price'] as num?)?.toInt() ?? 0)}',
                      ),
                      trailing: Text(
                        b['status'] == 'completed' &&
                                paidBookingIds.contains(b['id'])
                            ? formatRupiah(
                                (b['partner_amount'] as num?)?.toInt() ?? 0,
                              )
                            : b['status'] == 'completed'
                                ? 'Belum lunas'
                                : '-',
                        style: Theme.of(context).textTheme.titleSmall,
                      ),
                    ),
                  ),
              if (bookings.length >= 100)
                const Padding(
                  padding: EdgeInsets.only(top: 8),
                  child: Text(
                    'Angka di atas dihitung dari 100 pesanan terakhir '
                    'yang dimuat.',
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}
