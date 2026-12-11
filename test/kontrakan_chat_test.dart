import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sewaan/features/kontrakan/kontrakan_status.dart';

void main() {
  group('shouldShowKontrakanChatButton (Phase 37)', () {
    test('tampil selama koordinasi survei/deal', () {
      for (final s in <String>[
        'menunggu_konfirmasi',
        'menunggu_survei',
        'deal',
      ]) {
        expect(shouldShowKontrakanChatButton(s), isTrue, reason: s);
      }
    });

    test('tidak tampil sebelum bayar / status akhir / tidak cocok', () {
      for (final s in <String>[
        'menunggu_bayar',
        'survei_tidak_cocok',
        'refund',
        'dana_diteruskan',
        'batal',
      ]) {
        expect(shouldShowKontrakanChatButton(s), isFalse, reason: s);
      }
    });

    test('tidak tampil untuk status tak dikenal', () {
      expect(shouldShowKontrakanChatButton(''), isFalse);
    });
  });

  group('migrasi 0034 (chat kontrakan)', () {
    test('kolom + indeks unik + klausul pemilik, klausul 0033 utuh', () {
      final sql = File('supabase/migrations/0034_kontrakan_chat.sql')
          .readAsStringSync();
      expect(sql, contains('add column if not exists kontrakan_order_id'));
      expect(
        sql,
        contains('conversations_partner_one_per_kontrakan_order'),
      );
      // Indeks tanpa-booking dibuat ulang supaya thread kontrakan
      // tidak bertabrakan dengan chat dari kartu mitra.
      expect(
        sql,
        contains('drop index if exists conversations_partner_one_without_booking'),
      );
      expect(sql, contains('kontrakan_order_id is null'));
      // Klausul booking dari 0033 dipertahankan persis.
      expect(sql, contains('b.customer_id = conversations.customer_id'));
      expect(sql, contains('pp.user_id = auth.uid()'));
      // Klausul pemilik kontrakan: pesanan miliknya, penyewa cocok.
      expect(sql, contains('kontrakan_order_id is not null'));
      expect(sql, contains('o.renter_id = conversations.customer_id'));
      expect(sql, contains('l.owner_id'));
    });
  });
}
