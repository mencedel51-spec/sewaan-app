// Alasan penolakan mitra (Phase 25): Tolak dari daftar Pesanan
// WAJIB dialog alasan yang sama seperti di Detail — bukan placeholder
// 'Mitra: rejected' (bukti live 11 Des 03:07 WIB).
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sewaan/features/partner/reject_reason.dart';

void main() {
  group('normalizeRejectReason (Phase 25)', () {
    test('alasan asli dipangkas spasi ujungnya', () {
      expect(normalizeRejectReason('  jadwal bentrok  '), 'jadwal bentrok');
    });

    test('kosong dan hanya spasi -> null', () {
      expect(normalizeRejectReason(''), isNull);
      expect(normalizeRejectReason('   '), isNull);
      expect(normalizeRejectReason(null), isNull);
    });

    test('placeholder lama -> null', () {
      expect(normalizeRejectReason('Mitra: rejected'), isNull);
      expect(normalizeRejectReason('  Mitra: rejected  '), isNull);
    });

    test('alasan lain yang menyebut rejected tetap lolos', () {
      expect(
        normalizeRejectReason('pelanggan menolak jadwal'),
        'pelanggan menolak jadwal',
      );
    });
  });

  group('transitionNote (Phase 25)', () {
    test('tolak + alasan asli -> alasan itu', () {
      expect(
        transitionNote(toStatus: 'rejected', reason: 'jadwal bentrok'),
        'jadwal bentrok',
      );
    });

    test('tolak tanpa alasan -> lempar (bukan placeholder diam-diam)', () {
      expect(
        () => transitionNote(toStatus: 'rejected'),
        throwsArgumentError,
      );
      expect(
        () => transitionNote(toStatus: 'rejected', reason: '   '),
        throwsArgumentError,
      );
      expect(
        () => transitionNote(toStatus: 'rejected', reason: 'Mitra: rejected'),
        throwsArgumentError,
      );
    });

    test('status lain memakai label default', () {
      expect(transitionNote(toStatus: 'accepted'), 'Mitra: accepted');
      expect(transitionNote(toStatus: 'on_the_way'), 'Mitra: on_the_way');
      expect(transitionNote(toStatus: 'completed'), 'Mitra: completed');
    });
  });

  group('askRejectReason dengan parameter kustom (Phase 28)', () {
    // Pompa tombol yang membuka dialog; dialog dibiarkan terbuka
    // (onOpen tidak ditunggu — test hanya memeriksa tampilannya,
    // kecuali test yang menutup dialog dan memeriksa hasilnya).
    Future<void> openDialog(
      WidgetTester tester, {
      required Future<void> Function(BuildContext context) onOpen,
    }) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () => onOpen(context),
              child: const Text('Buka'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Buka'));
      await tester.pumpAndSettle();
    }

    testWidgets('judul + deskripsi + label kustom tampil', (tester) async {
      await openDialog(
        tester,
        onOpen: (context) async {
          await askRejectReason(
            context,
            title: 'Tolak pembayaran',
            description: 'Pembayaran ditandai gagal dan pesanan dibatalkan.',
            fieldLabel: 'Alasan penolakan (wajib)',
            hint: 'cth: bukti tidak valid',
            confirmLabel: 'Tolak Pembayaran',
          );
        },
      );
      expect(find.text('Tolak pembayaran'), findsOneWidget);
      expect(
        find.text('Pembayaran ditandai gagal dan pesanan dibatalkan.'),
        findsOneWidget,
      );
      expect(find.text('Alasan penolakan (wajib)'), findsOneWidget);
      expect(find.text('Tolak Pembayaran'), findsOneWidget);
    });

    testWidgets('konfirmasi nonaktif selama alasan kosong', (tester) async {
      await openDialog(
        tester,
        onOpen: (context) async {
          await askRejectReason(
            context,
            title: 'Tolak pembayaran',
            confirmLabel: 'Tolak Pembayaran',
          );
        },
      );
      final button = tester.widget<FilledButton>(
        find.widgetWithText(FilledButton, 'Tolak Pembayaran'),
      );
      expect(button.onPressed, isNull);
    });

    testWidgets('alasan yang diketik dikembalikan (dipangkas)', (tester) async {
      String? result;
      await openDialog(
        tester,
        onOpen: (context) async {
          result = await askRejectReason(
            context,
            title: 'Tolak pembayaran',
            confirmLabel: 'Tolak Pembayaran',
          );
        },
      );
      await tester.enterText(find.byType(TextField), '  bukti tidak valid  ');
      await tester.pumpAndSettle();
      await tester.tap(find.text('Tolak Pembayaran'));
      await tester.pumpAndSettle();
      expect(result, 'bukti tidak valid');
    });

    testWidgets('Batal mengembalikan null (tidak ada penolakan)', (tester) async {
      String? result = 'belum-dipanggil';
      await openDialog(
        tester,
        onOpen: (context) async {
          result = await askRejectReason(context);
        },
      );
      expect(find.text('Tolak pesanan'), findsOneWidget);
      await tester.tap(find.text('Batal'));
      await tester.pumpAndSettle();
      expect(result, isNull);
    });
  });
}
