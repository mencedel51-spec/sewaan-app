// Regression guard untuk transition_booking() (migrasi 0026).
//
// Pelajaran Phase 17: migrasi 0023 membangun ulang fungsi dari 0003
// dan MENGEMBALIKAN syarat (v_role = 'partner' AND
// v_is_owner_partner) yang sudah dihapus 0013 — semua mitra normal
// (role customer) jadi tidak bisa Terima/Tolak/Berangkat/Mulai/
// Selesai. Test ini membaca file migrasi 0026 dan memastikan aturan
// 0013 ada, gate 0023 dipertahankan, dan pola regresi tidak ada.
//
// Test membaca file dari root proyek (cwd flutter test = root paket).
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

String readMigration(String name) =>
    File('supabase/migrations/$name').readAsStringSync();

void main() {
  group('transition_booking migrasi 0026 (regresi 0023)', () {
    late String sql;

    setUpAll(() {
      sql = readMigration('0026_restore_partner_owner_gate.sql');
    });

    test('pola regresi tidak ada: tanpa syarat role partner', () {
      expect(
        sql.contains("v_role = 'partner' and v_is_owner_partner"),
        isFalse,
        reason:
            '0023 mengembalikan syarat role; 0026 harus memakai '
            'v_is_owner_partner saja.',
      );
    });

    test('aksi mitra cukup v_is_owner_partner (5 cabang)', () {
      final count = 'if not v_is_owner_partner then'.allMatches(sql).length;
      // accepted, rejected, on_the_way, in_progress, completed.
      expect(count, 5);
    });

    test('mitra pemilik tidak boleh membatalkan (aturan 0013)', () {
      expect(
        sql.contains(
          "if v_is_owner_partner then\n"
          "        raise exception 'SEWAAN: mitra tidak boleh membatalkan",
        ),
        isTrue,
      );
    });

    test('gate QRIS/transfer 0023 dipertahankan', () {
      expect(sql.contains('transfer_claimed_at is null'), isTrue);
      expect(sql.contains("method <> 'cash'"), isTrue);
      expect(
        sql.contains(
          'mitra hanya boleh menerima setelah pelanggan mengklaim sudah bayar',
        ),
        isTrue,
      );
    });

    test('perbaikan 0013 lain ikut dipulihkan', () {
      // A1: anti-impersonasi.
      expect(sql.contains('is_service_role()'), isTrue);
      expect(
        sql.contains('auth.uid() is distinct from p_actor_id'),
        isTrue,
      );
      // E-H1: guard completed butuh paid (bila setting aktif).
      expect(sql.contains('require_paid_before_completed()'), isTrue);
      // P1-KOMISI: sinkronisasi snapshot komisi.
      expect(
        sql.contains('commission_amount = c.commission_amount'),
        isTrue,
      );
      // P1-F: reset flag internal di akhir jalur sukses.
      expect(
        sql.contains("set_config('sewaan.internal_update', 'false', true)"),
        isTrue,
      );
      // Pengerasan search_path.
      expect(sql.contains("set search_path = ''"), isTrue);
    });

    test('penolakan tetap wajib alasan', () {
      expect(
        sql.contains('penolakan wajib disertai alasan'),
        isTrue,
      );
    });
  });

  group('admin payment decision migrasi 0027 (Phase 23)', () {
    late String sql;

    setUpAll(() {
      sql = readMigration('0027_admin_payment_decision.sql');
    });

    test('RPC admin_set_payment_status ada + hanya admin', () {
      expect(sql.contains('admin_set_payment_status'), isTrue);
      expect(sql.contains('public.is_admin()'), isTrue);
      expect(
        sql.contains(
          "revoke execute on function public.admin_set_payment_status(uuid, text, text) from public",
        ),
        isTrue,
      );
      expect(
        sql.contains(
          "grant execute on function public.admin_set_payment_status(uuid, text, text) to authenticated",
        ),
        isTrue,
      );
    });

    test('paid + failed ditangani, tunai ditolak', () {
      expect(sql.contains("p_to_status not in ('paid', 'failed')"), isTrue);
      expect(sql.contains("set status = 'paid'"), isTrue);
      expect(sql.contains("set status = 'failed'"), isTrue);
      expect(sql.contains("v_pay.method = 'cash'"), isTrue);
    });

    test('tolak membatalkan pesanan lewat transition_booking', () {
      expect(
        sql.contains(
          "perform public.transition_booking(\n            v_pay.booking_id, 'cancelled', v_admin_id,",
        ),
        isTrue,
      );
      expect(sql.contains('booking_cancelled'), isTrue);
    });

    test('transition_booking di 0027 tetap bebas pola regresi', () {
      expect(
        sql.contains("v_role = 'partner' and v_is_owner_partner"),
        isFalse,
      );
      expect('if not v_is_owner_partner then'.allMatches(sql).length, 5);
    });

    test('gate Terima menolak payment failed', () {
      expect(sql.contains("and status = 'failed'"), isTrue);
      expect(
        sql.contains('pembayaran pesanan % ditolak admin'),
        isTrue,
      );
    });
  });
}
