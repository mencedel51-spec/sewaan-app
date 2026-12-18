import 'package:flutter_test/flutter_test.dart';
import 'package:sewaan/core/errors.dart';

void main() {
  group('SewaanErrorMessages.from', () {
    test('42501 pesan warga tanpa kode/istilah teknis (build 68)', () {
      final message = SewaanErrorMessages.from(
        'PostgrestException(message: permission denied for table '
        'kontrakan_listings, code: 42501, details: Forbidden)',
      );
      expect(message, contains('diperbaiki'));
      expect(message, isNot(contains('42501')));
      expect(message, isNot(contains('migrasi')));
    });

    test('insufficient_privilege juga pesan warga sederhana', () {
      final message = SewaanErrorMessages.from('ERROR: insufficient_privilege');
      expect(message, contains('diperbaiki'));
      expect(message, isNot(contains('insufficient_privilege')));
    });

    test('PGRST205 pesan warga tanpa Supabase Cloud (build 68)', () {
      final message = SewaanErrorMessages.from(
        'PGRST205: Could not find the table',
      );
      expect(message, contains('diperbaiki'));
      expect(message, isNot(contains('Supabase')));
    });

    test('error tak dikenal tetap pesan generik (regresi)', () {
      final message = SewaanErrorMessages.from('sesuatu yang aneh');
      expect(
        message,
        'Terjadi kesalahan. Coba lagi sebentar lagi. '
        'Bila terus gagal, hubungi bantuan.',
      );
    });
  });
}
