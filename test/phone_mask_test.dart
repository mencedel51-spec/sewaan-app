import 'package:flutter_test/flutter_test.dart';
import 'package:sewaan/core/validators.dart';

void main() {
  test('nomor HP disamarkan, hanya 4 digit terakhir terlihat', () {
    expect(
      SewaanValidators.maskPhone('+6281234561808'),
      '+62••••••1808',
    );
    expect(
      SewaanValidators.maskPhone('081234561808'),
      '+62••••••1808',
    );
    expect(SewaanValidators.maskPhone(null), '••••••••');
    expect(SewaanValidators.maskPhone('bukan nomor'), '••••••••');
  });
}
