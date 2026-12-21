// Mode layanan per layanan (perintah Riki 21 Des 2026): Urut/Pijit
// tidak boleh kena mode Online/guru; Online hanya pendidikan.
import 'package:flutter_test/flutter_test.dart';
import 'package:sewaan/core/work_mode.dart';

void main() {
  test('urut pijit tanpa online dan tanpa guru', () {
    final modes = workModesForService(slug: 'urut-pijit', name: 'Urut/Pijit');
    expect(modes, [workModeCustomerHome, workModePartnerHome]);
    expect(modes, isNot(contains(workModeOnline)));
    expect(modes.join(' '), isNot(contains('guru')));
  });

  test('pendidikan boleh online', () {
    for (final name in ['Les Privat', 'Guru Ngaji', 'Bimbel Persiapan Ujian']) {
      expect(
        workModesForService(name: name),
        contains(workModeOnline),
        reason: name,
      );
    }
  });

  test('layanan fisik lain tanpa online', () {
    for (final slug in ['bekam', 'salon-muslimah-panggilan', 'cuci-motor']) {
      expect(
        workModesForService(slug: slug),
        isNot(contains(workModeOnline)),
        reason: slug,
      );
    }
  });
}
