// Uji setor biaya layanan tunai (0077, build 72): label status,
// total belum disetor, dan kartu Dompet Mitra (tampil/hilang,
// tombol QRIS + potong saldo, status menunggu admin).
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sewaan/core/errors.dart';
import 'package:sewaan/features/partner/service_fee_deposit_section.dart';

ServiceFeeDeposit deposit({
  String id = 'd1',
  String status = 'unpaid',
  int amount = 1000,
  String? adminNote,
}) => ServiceFeeDeposit(
  id: id,
  bookingCode: 'SWN-20261219-0001',
  amount: amount,
  status: status,
  adminNote: adminNote,
);

Widget wrap(Widget child) => MaterialApp(home: Scaffold(body: child));

void main() {
  group('label status', () {
    test('semua status berbahasa sederhana', () {
      expect(serviceFeeDepositStatusLabel('unpaid'), 'Belum disetor');
      expect(
        serviceFeeDepositStatusLabel('claimed'),
        'Menunggu konfirmasi admin',
      );
      expect(serviceFeeDepositStatusLabel('paid'), 'Lunas');
      expect(serviceFeeDepositStatusLabel('cancelled'), 'Dibatalkan');
    });
  });

  group('total belum disetor', () {
    test('hanya unpaid yang dihitung, claimed tidak dobel', () {
      expect(
        serviceFeeDepositOutstanding([
          deposit(),
          deposit(id: 'd2'),
          deposit(id: 'd3', status: 'claimed'),
        ]),
        2000,
      );
      expect(serviceFeeDepositOutstanding(const []), 0);
    });
  });

  group('kartu setor', () {
    testWidgets('tidak ada tagihan = kartu tidak tampil', (tester) async {
      await tester.pumpWidget(
        wrap(
          ServiceFeeDepositCard(
            deposits: const [],
            balance: 5000,
            onClaimQris: (_) {},
            onPayWallet: (_) {},
          ),
        ),
      );
      expect(find.text('Setor Biaya Layanan'), findsNothing);
    });

    testWidgets('belum setor: jumlah, pesanan, dua tombol setor', (
      tester,
    ) async {
      ServiceFeeDeposit? claimed;
      ServiceFeeDeposit? walletPaid;
      await tester.pumpWidget(
        wrap(
          ServiceFeeDepositCard(
            deposits: [deposit()],
            balance: 5000,
            onClaimQris: (d) => claimed = d,
            onPayWallet: (d) => walletPaid = d,
          ),
        ),
      );
      expect(find.text('Setor Biaya Layanan'), findsOneWidget);
      expect(find.textContaining('SWN-20261219-0001'), findsOneWidget);
      expect(find.textContaining('Rp 1.000'), findsWidgets);
      expect(find.text('Belum disetor'), findsOneWidget);
      expect(find.textContaining('Upah Anda tetap utuh'), findsOneWidget);
      await tester.tap(find.text('Setor via QRIS'));
      expect(claimed?.id, 'd1');
      await tester.tap(find.text('Potong Saldo'));
      expect(walletPaid?.id, 'd1');
    });

    testWidgets('saldo kurang: potong saldo mati + penjelasan', (tester) async {
      await tester.pumpWidget(
        wrap(
          ServiceFeeDepositCard(
            deposits: [deposit()],
            balance: 500,
            onClaimQris: (_) {},
            onPayWallet: (_) {},
          ),
        ),
      );
      final button = tester.widget<OutlinedButton>(
        find.widgetWithText(OutlinedButton, 'Potong Saldo'),
      );
      expect(button.onPressed, isNull);
      expect(find.textContaining('belum cukup'), findsOneWidget);
      // QRIS tetap bisa.
      final qris = tester.widget<FilledButton>(
        find.widgetWithText(FilledButton, 'Setor via QRIS'),
      );
      expect(qris.onPressed, isNotNull);
    });

    testWidgets('menunggu admin: tanpa tombol setor lagi', (tester) async {
      await tester.pumpWidget(
        wrap(
          ServiceFeeDepositCard(
            deposits: [deposit(status: 'claimed')],
            balance: 5000,
            onClaimQris: (_) {},
            onPayWallet: (_) {},
          ),
        ),
      );
      expect(find.text('Menunggu konfirmasi admin'), findsOneWidget);
      expect(find.textContaining('Jangan setor lagi'), findsOneWidget);
      expect(find.text('Setor via QRIS'), findsNothing);
      expect(find.text('Potong Saldo'), findsNothing);
    });

    testWidgets('ditolak admin: catatan tampil, bisa setor ulang', (
      tester,
    ) async {
      await tester.pumpWidget(
        wrap(
          ServiceFeeDepositCard(
            deposits: [deposit(adminNote: 'Mutasi QRIS belum masuk')],
            balance: 0,
            onClaimQris: (_) {},
            onPayWallet: (_) {},
          ),
        ),
      );
      expect(
        find.text('Catatan admin: Mutasi QRIS belum masuk'),
        findsOneWidget,
      );
      expect(find.text('Setor via QRIS'), findsOneWidget);
    });
  });

  group('pesan galat RPC setor', () {
    test('pesan server diteruskan apa adanya', () {
      expect(
        SewaanErrorMessages.from(
          Exception(
            'PostgrestException(message: Saldo dompet Anda tidak '
            'cukup. Setor lewat QRIS saja., code: P0001)',
          ),
        ),
        'Saldo dompet Anda tidak cukup. Setor lewat QRIS saja.',
      );
      expect(
        SewaanErrorMessages.from(
          Exception(
            'PostgrestException(message: Tagihan ini sudah tidak '
            'perlu disetor., code: P0001)',
          ),
        ),
        'Tagihan ini sudah tidak perlu disetor.',
      );
    });
  });
}
