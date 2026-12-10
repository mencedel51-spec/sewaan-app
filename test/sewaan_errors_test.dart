import 'package:flutter_test/flutter_test.dart';
import 'package:sewaan/core/errors.dart';

void main() {
  group('SewaanErrorMessages.from', () {
    test('42501 menyebut izin database + kode + minta admin push migrasi', () {
      final message = SewaanErrorMessages.from(
        'PostgrestException(message: permission denied for table '
        'kontrakan_listings, code: 42501, details: Forbidden)',
      );
      expect(message, contains('Izin database belum diberikan'));
      expect(message, contains('42501'));
      expect(message, contains('migrasi'));
    });

    test('insufficient_privilege juga dipetakan ke pesan 42501', () {
      final message = SewaanErrorMessages.from(
        'ERROR: insufficient_privilege',
      );
      expect(message, contains('Izin database belum diberikan'));
    });

    test('PGRST205 tetap pesan migrasi belum ada (regresi)', () {
      final message = SewaanErrorMessages.from(
        'PGRST205: Could not find the table',
      );
      expect(message, contains('belum ada di Supabase Cloud'));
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
