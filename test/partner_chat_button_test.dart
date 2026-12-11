import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sewaan/features/partner/partner_chat_button.dart';

void main() {
  group('shouldShowChatCustomerButton (perintah Riki 11 Des 2026)', () {
    test('tampil di pesanan aktif (termasuk pending + accepted)', () {
      for (final s in <String>[
        'pending',
        'accepted',
        'on_the_way',
        'in_progress',
      ]) {
        expect(shouldShowChatCustomerButton(s), isTrue, reason: s);
      }
    });

    test('tidak tampil di pesanan selesai/batal/ditolak/sengketa', () {
      for (final s in <String>[
        'completed',
        'cancelled',
        'rejected',
        'disputed',
      ]) {
        expect(shouldShowChatCustomerButton(s), isFalse, reason: s);
      }
    });

    test('tidak tampil untuk status tak dikenal', () {
      expect(shouldShowChatCustomerButton(''), isFalse);
      expect(shouldShowChatCustomerButton('selesai'), isFalse);
    });
  });

  group('partnerChatThreadRoute', () {
    test('membuka thread di rute chat mitra yang sama dengan daftar', () {
      expect(partnerChatThreadRoute('abc-123'), '/partner/chat/abc-123');
    });
  });

  group('migrasi 0033 (mitra memulai chat)', () {
    test('kebijakan insert diperluas sempit untuk mitra pemilik pesanan',
        () {
      final sql = File('supabase/migrations/0033_partner_start_chat.sql')
          .readAsStringSync();
      expect(sql, contains('drop policy if exists conversations_insert_owner'));
      expect(sql, contains('create policy conversations_insert_owner'));
      // Jalur lama tetap ada (pelanggan + admin).
      expect(sql, contains('customer_id = auth.uid()'));
      expect(sql, contains('is_admin()'));
      // Jalur mitra: hanya kind partner, dirinya sendiri, booking
      // terisi, pesanan miliknya, pelanggan cocok dengan pesanan.
      expect(sql, contains("kind = 'partner'"));
      expect(sql, contains('partner_id = auth.uid()'));
      expect(sql, contains('booking_id is not null'));
      expect(sql, contains('b.customer_id = conversations.customer_id'));
      expect(sql, contains('pp.user_id = auth.uid()'));
    });
  });
}
