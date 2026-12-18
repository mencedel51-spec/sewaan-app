// Kotak masuk notifikasi + alasan pembatalan (Phase 28).
//
// Bukti: penolakan 0008 menulis 4 baris notifications (2x "Pesanan
// dibatalkan" + 2x "Pembayaran ditolak") karena RPC 0027 memanggil
// transition_booking (yang memberi tahu soal batal) LALU memberi
// tahu sendiri soal tolak. Migrasi 0028 menyatukan jadi SATU baris
// per penerima, dan aplikasi kini benar-benar membaca tabel itu
// (lonceng + daftar + notifikasi lokal via polling).
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sewaan/core/notification_inbox.dart';
import 'package:sewaan/features/booking/booking_timeline.dart';
import 'package:sewaan/features/notification/notification_bell.dart';
import 'package:sewaan/features/notification/notification_list_page.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

String readMigration(String name) =>
    File('supabase/migrations/$name').readAsStringSync();

void main() {
  group('inboxMessageFor (Phase 28)', () {
    test('judul + isi dipakai apa adanya', () {
      final m = inboxMessageFor({
        'title': 'Pembayaran ditolak',
        'body': 'Pembayaran pesanan SWN-1 ditolak admin: bukti tidak valid.',
      });
      expect(m.title, 'Pembayaran ditolak');
      expect(m.body, contains('bukti tidak valid'));
    });

    test('judul kosong -> judul fallback', () {
      expect(inboxMessageFor({'title': '  ', 'body': 'x'}).title,
          'Notifikasi SEWAAN');
      expect(inboxMessageFor({'body': 'x'}).title, 'Notifikasi SEWAAN');
    });

    test('isi kosong -> string kosong (bukan null)', () {
      expect(inboxMessageFor({'title': 'T'}).body, '');
    });
  });

  group('latestNoteForStatus (Phase 28)', () {
    test('mengambil note baris TERAKHIR status yang diminta', () {
      final history = [
        {'to_status': 'cancelled', 'note': 'alasan lama'},
        {'to_status': 'accepted', 'note': 'Mitra: accepted'},
        {'to_status': 'cancelled', 'note': 'Pembayaran ditolak admin: bukti tidak valid'},
      ];
      expect(
        latestNoteForStatus(history, 'cancelled'),
        'Pembayaran ditolak admin: bukti tidak valid',
      );
      expect(
        latestNoteForStatus(history, 'accepted'),
        'Mitra: accepted',
      );
    });

    test('null bila tidak ada baris / note kosong', () {
      expect(latestNoteForStatus([], 'cancelled'), isNull);
      expect(
        latestNoteForStatus([
          {'to_status': 'cancelled', 'note': '   '},
          {'to_status': 'cancelled'},
        ], 'cancelled'),
        isNull,
      );
    });
  });

  group('migrasi 0028: satu notifikasi per penerima (Phase 28)', () {
    late String sql;

    setUpAll(() {
      sql = readMigration('0028_admin_payment_notify_once.sql');
    });

    test('notify_user diam bila flag skip_notify menyala', () {
      expect(sql, contains("current_setting('sewaan.skip_notify', true)"));
      expect(sql, contains("= 'true'"));
    });

    test('flag dinyalakan sebelum transition_booking, dimatikan sesudahnya', () {
      expect(
        sql,
        contains("set_config('sewaan.skip_notify', 'true', true)"),
      );
      // Dua kali dimatikan: jalur sukses + jalur exception.
      expect(
        "set_config('sewaan.skip_notify', 'false', true)"
            .allMatches(sql)
            .length,
        2,
      );
      final onIndex =
          sql.indexOf("set_config('sewaan.skip_notify', 'true', true)");
      final callIndex = sql.indexOf('perform public.transition_booking(');
      expect(onIndex, greaterThan(0));
      expect(callIndex, greaterThan(onIndex));
    });

    test('cabang failed: SATU notifikasi gabungan per penerima', () {
      // Hitung di badan SQL saja (komentar header juga menyebut
      // kalimatnya sekali).
      final body = sql.substring(sql.indexOf('create or replace function'));
      // Badan gabungan: tolak + alasan + batal — dua kali
      // (pelanggan + mitra).
      expect('. Pesanan dibatalkan.'.allMatches(body).length, 2);
      // Tidak ada lagi judul notifikasi 'Pesanan dibatalkan' yang
      // terpisah di RPC ini (0028 tidak mendefinisikan ulang
      // transition_booking; batal hanya muncul di badan gabungan).
      expect(body.contains("'Pesanan dibatalkan',"), isFalse);
      // Judul gabungannya tetap 'Pembayaran ditolak' (dua kali).
      expect("'Pembayaran ditolak',".allMatches(body).length, 2);
    });

    test('cabang paid tidak berubah (dua notifikasi berbeda)', () {
      expect(sql, contains("'Pembayaran diterima',"));
      expect(sql, contains("'Pembayaran lunas',"));
    });

    test('grant tetap hanya authenticated; public dicabut', () {
      expect(
        sql,
        contains(
          'grant execute on function public.admin_set_payment_status(uuid, text, text) to authenticated;',
        ),
      );
      expect(
        sql,
        contains(
          'revoke execute on function public.admin_set_payment_status(uuid, text, text) from public;',
        ),
      );
    });
  });

  group('lonceng + daftar notifikasi (Phase 28)', () {
    setUpAll(() async {
      TestWidgetsFlutterBinding.ensureInitialized();
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
        const MethodChannel('plugins.flutter.io/shared_preferences'),
        (MethodCall call) async {
          if (call.method == 'getAll') return <String, Object>{};
          return null;
        },
      );
      await Supabase.initialize(
        url: 'https://example.supabase.co',
        anonKey: 'dummy-anon-key-for-widget-test',
      );
    });

    testWidgets('lonceng tetap tampil tanpa badge bila hitung gagal',
        (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            appBar: AppBar(
              actions: const [NotificationBell(route: '/customer/notifikasi')],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byIcon(Icons.notifications_none), findsOneWidget);
      // Tanpa angka badge (hitung gagal -> 0).
      expect(find.byType(Badge), findsNothing);
    });

    testWidgets('daftar menampilkan error jujur bila query gagal',
        (tester) async {
      await tester.pumpWidget(
        const MaterialApp(home: NotificationListPage()),
      );
      await tester.pumpAndSettle();
      // Build 68: error tidak lagi ditelan jadi "Belum ada".
      expect(
        find.textContaining('Notifikasi belum bisa dimuat'),
        findsOneWidget,
      );
      expect(find.text('Belum ada notifikasi'), findsNothing);
    });
  });

  group('notifikasi admin mitra baru (migrasi 0036)', () {
    test('ketuk notifikasi verification membuka Verifikasi Mitra', () {
      expect(notificationTapRoute('verification'), '/admin/verifikasi-mitra');
      expect(notificationTapRoute('booking_update'), isNull);
      expect(notificationTapRoute('payment'), isNull);
      expect(notificationTapRoute(null), isNull);
    });

    test('migrasi 0036: trigger pending -> semua admin', () {
      final sql = File(
        'supabase/migrations/0036_admin_new_partner_notification.sql',
      ).readAsStringSync();
      expect(sql, contains('notify_admins_new_partner'));
      expect(sql, contains("new.verification_status = 'pending'"));
      expect(sql, contains("u.role = 'admin'"));
      expect(sql, contains('security definer'));
      expect(sql, contains("'Mitra baru mendaftar'"));
    });
  });
}
