import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sewaan/features/kontrakan/kontrakan_status.dart';

void main() {
  group('shouldShowKontrakanChatButton (Phase 37)', () {
    test('tampil selama koordinasi survei/deal', () {
      for (final s in <String>[
        'menunggu_survei',
        'menunggu_pembayaran',
        'menunggu_konfirmasi',
        'terbayar_ditahan',
        'deal',
      ]) {
        expect(shouldShowKontrakanChatButton(s), isTrue, reason: s);
      }
    });

    test('tidak tampil jalur langsung sebelum bayar / akhir / tidak cocok', () {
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

  group('alur kontrakan baru (migrasi 0037)', () {
    test('label tampil: survei dijadwalkan bila sudah sepakat', () {
      expect(
        kontrakanDisplayStatusLabel('menunggu_survei'),
        'Menunggu survei',
      );
      expect(
        kontrakanDisplayStatusLabel(
          'menunggu_survei',
          surveyAgreedAt: DateTime(2026, 12, 13, 10),
        ),
        'Survei dijadwalkan',
      );
      expect(
        kontrakanDisplayStatusLabel('terbayar_ditahan'),
        'Terbayar — ditahan SEWAAN',
      );
    });

    test('migrasi 0037: survei gratis + QRIS ditahan', () {
      final sql = File(
        'supabase/migrations/0037_kontrakan_survey_first_flow.sql',
      ).readAsStringSync();
      expect(sql, contains('menunggu_pembayaran'));
      expect(sql, contains('terbayar_ditahan'));
      expect(sql, contains("'qris'"));
      expect(sql, contains('kontrakan_orders_initial_status'));
      expect(sql, contains('coalesce(auth.uid(), p_actor_id)'));
    });
  });

  group('tunai langsung ke pemilik (migrasi 0038)', () {
    test('aksi penyewa/pemilik selama jalur tunai pemilik', () {
      expect(
        kontrakanRenterActions('menunggu_pembayaran'),
        ['bayar', 'tunai_pemilik', 'batal'],
      );
      expect(
        kontrakanRenterActions(
          'menunggu_pembayaran',
          paymentMethod: 'tunai_pemilik',
        ),
        ['konfirmasi_tunai_pemilik', 'foto_serah_terima'],
      );
      expect(
        kontrakanOwnerActions('menunggu_pembayaran'),
        ['konfirmasi_tunai_pemilik', 'foto_serah_terima'],
      );
      expect(
        kontrakanOwnerActions(
          'menunggu_pembayaran',
          paymentMethod: 'qris',
        ),
        isEmpty,
      );
      expect(
        kontrakanAdminActions('menunggu_verifikasi_serah_terima', 'survey'),
        ['verifikasi_serah_terima'],
      );
    });

    test('biaya layanan lewat tenggat 3 hari belum lunas = beku', () {
      final verified = DateTime(2026, 12, 12, 10);
      expect(
        kontrakanFeeOverdue(
          status: 'selesai',
          paymentMethod: 'tunai_pemilik',
          handoverVerifiedAt: verified,
          feePaidAt: null,
          now: DateTime(2026, 12, 14, 9),
        ),
        isFalse,
      );
      expect(
        kontrakanFeeOverdue(
          status: 'selesai',
          paymentMethod: 'tunai_pemilik',
          handoverVerifiedAt: verified,
          feePaidAt: null,
          now: DateTime(2026, 12, 15, 11),
        ),
        isTrue,
      );
      // fee_due_at snapshot server menang atas hitungan cadangan.
      expect(
        kontrakanFeeOverdue(
          status: 'selesai',
          paymentMethod: 'tunai_pemilik',
          handoverVerifiedAt: verified,
          feePaidAt: null,
          feeDueAt: DateTime(2026, 12, 20, 10),
          now: DateTime(2026, 12, 16),
        ),
        isFalse,
      );
      // Pengingat 1 hari sebelum tenggat.
      expect(
        kontrakanFeeReminderTime(
          DateTime(2026, 12, 15, 10),
          DateTime(2026, 12, 12, 10),
        ),
        DateTime(2026, 12, 14, 10),
      );
      expect(
        kontrakanFeeReminderTime(
          DateTime(2026, 12, 15, 10),
          DateTime(2026, 12, 14, 11),
        ),
        isNull,
      );
      expect(
        kontrakanFeeOverdue(
          status: 'selesai',
          paymentMethod: 'tunai_pemilik',
          handoverVerifiedAt: verified,
          feePaidAt: DateTime(2026, 12, 13, 12),
          now: DateTime(2026, 12, 20),
        ),
        isFalse,
      );
    });

    test('migrasi 0038: dua konfirmasi + foto + beku listing', () {
      final sql = File(
        'supabase/migrations/0038_kontrakan_direct_cash_owner.sql',
      ).readAsStringSync();
      expect(sql, contains('tunai_pemilik'));
      expect(sql, contains('menunggu_verifikasi_serah_terima'));
      expect(sql, contains('kontrakan_owner_fee_overdue'));
      expect(sql, contains('fee_lunas'));
      expect(sql, contains('kontrakan_set_handover_photo'));
    });
  });
}
