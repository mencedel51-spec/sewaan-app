import 'package:flutter_test/flutter_test.dart';
import 'package:sewaan/core/date_format.dart';

void main() {
  group('format jadwal + label bayar (perbaikan kecil 11 Des)', () {
    test('ISO UTC diformat Indonesia waktu lokal', () {
      final hasil = formatJadwalDariIso('2026-12-12T02:00:00+00:00');
      // Zona perangkat uji bisa beda; yang wajib: bukan ISO mentah,
      // ada nama hari + bulan Indonesia + pemisah titik jam.
      expect(hasil, isNot(contains('2026-12-12T')));
      expect(hasil, contains('Des 2026'));
      expect(hasil, matches(RegExp(r'\d{2}\.\d{2}')));
    });

    test('null/kosong/rusak aman', () {
      expect(formatJadwalDariIso(null), '-');
      expect(formatJadwalDariIso(''), '-');
      expect(formatJadwalDariIso('bukan-tanggal'), 'bukan-tanggal');
    });

    test('label metode bayar', () {
      expect(labelMetodeBayar('cash'), 'Tunai');
      expect(labelMetodeBayar('qris'), 'QRIS');
      expect(labelMetodeBayar(null), '-');
    });

    test('zona waktu Indonesia', () {
      expect(zonaWaktuIndonesia(const Duration(hours: 7)), 'WIB');
      expect(zonaWaktuIndonesia(const Duration(hours: 8)), 'WITA');
      expect(zonaWaktuIndonesia(const Duration(hours: 9)), 'WIT');
    });
  });
}
