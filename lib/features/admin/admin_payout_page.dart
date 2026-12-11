// SEWAAN Admin — Antrean Pencairan (0041).
//
// Pesanan jasa QRIS selesai terkonfirmasi + kontrakan QRIS
// ditahan/deal yang belum dicairkan. Admin transfer manual ke
// rekening pencairan mitra (siap salin), lalu menandai sudah
// ditransfer. Pesanan tunai tidak masuk antrean.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/money.dart';
import '../../core/result.dart';
import '../../data/repositories/kontrakan_repository.dart';
import '../../data/repositories/payout_repository.dart';

class AdminPayoutPage extends StatefulWidget {
  const AdminPayoutPage({super.key});

  @override
  State<AdminPayoutPage> createState() => _AdminPayoutPageState();
}

class _Loaded {
  const _Loaded({
    required this.bookings,
    required this.kontrakan,
    required this.accounts,
    required this.partnerNames,
  });

  final List<Map<String, dynamic>> bookings;
  final List<Map<String, dynamic>> kontrakan;
  final Map<String, PayoutAccount> accounts;
  final Map<String, String> partnerNames;
}

class _AdminPayoutPageState extends State<AdminPayoutPage> {
  final _repo = PayoutRepository();
  late Future<_Loaded> _future;
  String? _busyId;

  @override
  void initState() {
    super.initState();
    _future = _load();
  }

  Future<_Loaded> _load() async {
    final bookings = await _repo.bookingQueue();
    if (bookings is Fail<List<Map<String, dynamic>>>) {
      throw Exception(bookings.message);
    }
    final kontrakan = await _repo.kontrakanQueue();
    if (kontrakan is Fail<List<Map<String, dynamic>>>) {
      throw Exception(kontrakan.message);
    }
    final accounts = await _repo.allAccounts();
    final bookingList = bookings.value ?? const [];
    final kontrakanList = kontrakan.value ?? const [];
    final partnerIds = <String>{
      for (final b in bookingList) b['partner_id'] as String,
      for (final k in kontrakanList)
        if (k['kontrakan_listings'] is Map)
          (k['kontrakan_listings'] as Map)['owner_id'] as String,
    }.toList();
    final names = await KontrakanRepository().partnerNames(partnerIds);
    return _Loaded(
      bookings: bookingList,
      kontrakan: kontrakanList,
      accounts: accounts.value ?? const {},
      partnerNames: names.value ?? const {},
    );
  }

  Future<void> _copy(String text, String label) async {
    await Clipboard.setData(ClipboardData(text: text));
    if (!mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text('$label disalin.')));
  }

  Future<void> _markBooking(Map<String, dynamic> booking) async {
    setState(() => _busyId = booking['id'] as String);
    final result = await _repo.markBookingPaid(booking['id'] as String);
    if (!mounted) return;
    setState(() {
      _busyId = null;
      if (result is Ok<void>) _future = _load();
    });
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          result is Fail<void>
              ? result.message
              : 'Pencairan ${booking['booking_code']} ditandai cair.',
        ),
      ),
    );
  }

  Future<void> _markKontrakan(Map<String, dynamic> order) async {
    setState(() => _busyId = order['id'] as String);
    final result = await KontrakanRepository().transition(
      orderId: order['id'] as String,
      toStatus: 'dana_diteruskan',
    );
    if (!mounted) return;
    setState(() {
      _busyId = null;
      if (result is Ok<void>) _future = _load();
    });
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          result is Fail<void>
              ? result.message
              : 'Dana kontrakan ${order['order_code']} ditandai diteruskan.',
        ),
      ),
    );
  }

  Widget _accountLine(_Loaded loaded, String partnerId) {
    final account = loaded.accounts[partnerId];
    final scheme = Theme.of(context).colorScheme;
    if (account == null) {
      return Text(
        'Rekening pencairan belum diisi mitra — minta mitra '
        'mengisinya di Profil Mitra.',
        style: TextStyle(color: scheme.error),
      );
    }
    return Row(
      children: [
        Expanded(child: Text('Tujuan: ${account.label}')),
        IconButton(
          icon: const Icon(Icons.copy),
          tooltip: 'Salin nomor tujuan',
          onPressed: () => _copy(account.accountNumber, 'Nomor tujuan'),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Antrean Pencairan')),
      body: FutureBuilder<_Loaded>(
        future: _future,
        builder: (context, snap) {
          if (snap.connectionState == ConnectionState.waiting) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snap.hasError) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Text('${snap.error}'),
              ),
            );
          }
          final loaded = snap.data!;
          if (loaded.bookings.isEmpty && loaded.kontrakan.isEmpty) {
            return const Center(
              child: Padding(
                padding: EdgeInsets.all(24),
                child: Text(
                  'Antrean kosong. Pesanan QRIS selesai dan '
                  'kontrakan QRIS ditahan akan muncul di sini.',
                ),
              ),
            );
          }
          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              const Text(
                'Transfer manual ke tujuan mitra, lalu tandai '
                'sudah ditransfer. Pesanan tunai tidak masuk '
                'antrean (uang sudah di mitra).',
              ),
              const SizedBox(height: 16),
              Text(
                'Pesanan jasa (${loaded.bookings.length})',
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(height: 8),
              for (final booking in loaded.bookings)
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '${booking['booking_code']} • '
                          '${loaded.partnerNames[booking['partner_id']] ?? 'Mitra'}',
                          style: const TextStyle(
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                'Nominal: ${formatRupiah((booking['partner_amount'] as num).toInt())}',
                              ),
                            ),
                            IconButton(
                              icon: const Icon(Icons.copy),
                              tooltip: 'Salin nominal',
                              onPressed: () => _copy(
                                '${(booking['partner_amount'] as num).toInt()}',
                                'Nominal',
                              ),
                            ),
                          ],
                        ),
                        _accountLine(
                          loaded,
                          booking['partner_id'] as String,
                        ),
                        const SizedBox(height: 8),
                        FilledButton(
                          onPressed: _busyId == booking['id']
                              ? null
                              : () => _markBooking(booking),
                          child: const Text('Tandai Sudah Ditransfer'),
                        ),
                      ],
                    ),
                  ),
                ),
              const SizedBox(height: 16),
              Text(
                'Kontrakan (${loaded.kontrakan.length})',
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(height: 8),
              for (final order in loaded.kontrakan)
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '${order['order_code']} • '
                          '${loaded.partnerNames[(order['kontrakan_listings'] as Map?)?['owner_id']] ?? 'Pemilik'}',
                          style: const TextStyle(
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          order['status'] == 'deal'
                              ? 'Deal disepakati — teruskan ke pemilik.'
                              : 'Terbayar ditahan — teruskan setelah '
                                    'serah terima kunci.',
                        ),
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                'Nominal pemilik: ${formatRupiah((order['owner_amount'] as num).toInt())} '
                                '(sudah dikurangi biaya layanan)',
                              ),
                            ),
                            IconButton(
                              icon: const Icon(Icons.copy),
                              tooltip: 'Salin nominal',
                              onPressed: () => _copy(
                                '${(order['owner_amount'] as num).toInt()}',
                                'Nominal',
                              ),
                            ),
                          ],
                        ),
                        _accountLine(
                          loaded,
                          (order['kontrakan_listings'] as Map)['owner_id']
                              as String,
                        ),
                        const SizedBox(height: 8),
                        FilledButton(
                          onPressed: _busyId == order['id']
                              ? null
                              : () => _markKontrakan(order),
                          child: const Text('Tandai Dana Diteruskan'),
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}
