// Penjaga pemahaman yang dikoreksi Phase 24.
//
// Laporan Phase 23 sempat mengklaim toggle admin pengguna butuh
// kebijakan RLS baru — klaim itu SALAH. File 0002_rls.sql sudah
// mengizinkan admin mengubah baris users pengguna lain, dan trigger
// guard_users_role_change mengizinkan admin. Test ini mengunci
// pemahaman yang benar supaya tidak ada yang "memperbaiki" kebijakan
// ini dengan migrasi yang tidak perlu (atau menghapus klausul admin
// tanpa sadar).
//
// Bukti live (11 Des 02:59 WIB, pg_policies): users_update_own
// USING/WITH CHECK = (id = auth.uid() OR is_admin()).
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

String readMigration(String name) =>
    File('supabase/migrations/$name').readAsStringSync();

void main() {
  group('kebijakan admin atas tabel users (Phase 24)', () {
    late String sql;

    setUpAll(() {
      sql = readMigration('0002_rls.sql');
    });

    test('users_update_own mengizinkan admin (bukan hanya pemilik)', () {
      expect(
        sql.contains('create policy users_update_own on users for update'),
        isTrue,
      );
      expect(
        sql.contains('using (id = auth.uid() or is_admin())'),
        isTrue,
      );
      expect(
        sql.contains('with check (id = auth.uid() or is_admin())'),
        isTrue,
      );
    });

    test('guard mengizinkan perubahan role/is_active oleh admin', () {
      expect(
        sql.contains('create or replace function guard_users_role_change()'),
        isTrue,
      );
      expect(
        sql.contains('new.role is distinct from old.role'),
        isTrue,
      );
      expect(
        sql.contains('new.is_active is distinct from old.is_active'),
        isTrue,
      );
      expect(
        sql.contains('and not is_admin() and not is_internal()'),
        isTrue,
      );
    });

    test('tidak ada kebijakan update admin terpisah yang dibutuhkan', () {
      // Bila suatu saat ada users_update_admin, test ini mengingatkan
      // bahwa users_update_own sudah mencakup admin — duplikasi
      // kebijakan hanya menambah permukaan kebingungan.
      expect(sql.contains('users_update_admin'), isFalse);
    });
  });
}
