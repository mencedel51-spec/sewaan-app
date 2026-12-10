// SEWAAN — Transfer Bank Manual (scaffold; logika penuh Phase 9).
// Alur (migrasi 0006):
//  1. Tampilkan instruksi: bank + nomor rekening + nama pemilik +
//     jumlah persis + kode booking (dari platform_settings).
//  2. Pelanggan transfer dari bank/e-walletnya sendiri.
//  3. Pelanggan tekan "Saya sudah transfer" (+ boleh unggah bukti).
//  4. Status TETAP pending sampai ADMIN mengonfirmasi
//     (Edge Function confirm-manual-payment).
// BUKAN pembayaran gateway — jangan sebut sebagai QRIS/VA/e-wallet.
import 'package:flutter/material.dart';
import '../../app/theme.dart';
import '../../core/errors.dart';
import '../../data/models/booking.dart';
import '../../data/repositories/payment_repository.dart';
import '../../widgets/loading.dart';
import '../../widgets/primary_button.dart';

class ManualTransferPage extends StatefulWidget {
  const ManualTransferPage({super.key, required this.booking});
  final Booking booking;

  @override
  State<ManualTransferPage> createState() => _ManualTransferPageState();
}

class _ManualTransferPageState extends State<ManualTransferPage> {
  late Future<List<ManualBankAccount>> _accounts;
  bool _loading = false;
  String? _error;
  String? _doneMessage;

  @override
  void initState() {
    super.initState();
    _accounts = PaymentRepository().manualBankAccounts().then((r) {
      if (r.isFail) throw Exception(r.message);
      return r.value!;
    });
  }

  Future<void> _markTransferred() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      // Buat payment manual bila belum ada, lalu tandai sudah transfer.
      final created = await PaymentRepository().createManualPayment(
        bookingId: widget.booking.id,
        amount: widget.booking.totalPrice,
      );
      if (created.isFail) throw Exception(created.message);
      final marked = await PaymentRepository().markTransferred(
        paymentId: created.value!.id,
      );
      if (marked.isFail) throw Exception(marked.message);
      setState(() => _doneMessage =
          'Terima kasih! Transfer Anda akan diperiksa admin. '
          'Pesanan lanjut setelah admin mengonfirmasi.');
    } catch (e) {
      setState(() => _error = SewaanErrorMessages.from(e));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Transfer Bank (Manual)')),
      body: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Jumlah yang harus ditransfer: Rp${widget.booking.totalPrice}',
                style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
            const SizedBox(height: 8),
            Text('Kode pesanan (tulis di berita transfer): ${widget.booking.bookingCode}'),
            const SizedBox(height: 16),
            const Text(
              'Transfer ke salah satu rekening berikut, dengan jumlah PERSIS '
              'seperti di atas:',
              style: TextStyle(fontSize: 16),
            ),
            const SizedBox(height: 12),
            Expanded(
              child: FutureBuilder<List<ManualBankAccount>>(
                future: _accounts,
                builder: (context, snapshot) {
                  if (snapshot.connectionState == ConnectionState.waiting) {
                    return const SewaanLoading(message: 'Memuat rekening tujuan...');
                  }
                  if (snapshot.hasError || (snapshot.data ?? []).isEmpty) {
                    return const SewaanEmptyState(
                      icon: Icons.account_balance,
                      title: 'Rekening belum diatur',
                      subtitle: 'Admin SEWAAN belum mengisi rekening tujuan. '
                          'Silakan pilih Tunai atau hubungi bantuan.',
                    );
                  }
                  return ListView.builder(
                    itemCount: snapshot.data!.length,
                    itemBuilder: (context, index) {
                      final account = snapshot.data![index];
                      return Card(
                        child: ListTile(
                          leading: const Icon(Icons.account_balance, size: 32),
                          title: Text(account.bank),
                          subtitle: Text(
                            '${account.accountNumber}\na.n. ${account.holder}',
                          ),
                          isThreeLine: true,
                        ),
                      );
                    },
                  );
                },
              ),
            ),
            if (_doneMessage != null)
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: const Color(0xFFE6F7F1),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Text(
                  _doneMessage!,
                  style: const TextStyle(color: SewaanColors.onLight),
                ),
              ),
            if (_error != null) ...[
              const SizedBox(height: 12),
              Text(_error!, style: const TextStyle(color: Colors.red)),
            ],
            const SizedBox(height: 12),
            // TODO Phase 9: tombol unggah bukti ke bucket payment_proofs.
            PrimaryButton(
              label: 'Saya Sudah Transfer',
              onPressed: _markTransferred,
              isLoading: _loading,
              icon: Icons.check_circle,
            ),
            const SizedBox(height: 8),
            const Text(
              'Pesanan Anda diproses setelah admin mengonfirmasi transfer. '
              'Simpan bukti transfer Anda.',
              style: TextStyle(fontSize: 14),
            ),
          ],
        ),
      ),
    );
  }
}
