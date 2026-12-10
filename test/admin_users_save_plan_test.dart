// adminUserSavePlan (Phase 24): dialog Pengguna hanya memanggil
// layanan yang benar-benar berubah — jangan panggil Edge Function
// admin-set-role (belum di-deploy) saat peran tidak berubah.
import 'package:flutter_test/flutter_test.dart';
import 'package:sewaan/features/admin/admin_service.dart';

void main() {
  group('adminUserSavePlan (Phase 24)', () {
    test('tidak ada yang berubah -> tidak ada panggilan', () {
      final plan = adminUserSavePlan(
        initialRole: 'customer',
        role: 'customer',
        initialActive: true,
        active: true,
      );
      expect(plan.updateActive, isFalse);
      expect(plan.changeRole, isFalse);
    });

    test('hanya status aktif berubah -> hanya update', () {
      final plan = adminUserSavePlan(
        initialRole: 'customer',
        role: 'customer',
        initialActive: true,
        active: false,
      );
      expect(plan.updateActive, isTrue);
      expect(plan.changeRole, isFalse);
    });

    test('hanya peran berubah -> hanya setUserRole', () {
      final plan = adminUserSavePlan(
        initialRole: 'customer',
        role: 'admin',
        initialActive: true,
        active: true,
      );
      expect(plan.updateActive, isFalse);
      expect(plan.changeRole, isTrue);
    });

    test('keduanya berubah -> keduanya', () {
      final plan = adminUserSavePlan(
        initialRole: 'partner',
        role: 'admin',
        initialActive: true,
        active: false,
      );
      expect(plan.updateActive, isTrue);
      expect(plan.changeRole, isTrue);
    });

    test('diubah lalu dikembalikan -> tidak ada panggilan', () {
      final plan = adminUserSavePlan(
        initialRole: 'customer',
        role: 'customer',
        initialActive: false,
        active: false,
      );
      expect(plan.updateActive, isFalse);
      expect(plan.changeRole, isFalse);
    });
  });
}
