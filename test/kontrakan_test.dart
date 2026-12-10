import 'package:flutter_test/flutter_test.dart';
import 'package:sewaan/features/kontrakan/kontrakan_fee.dart';
import 'package:sewaan/features/kontrakan/kontrakan_status.dart';

void main() {
  group('kontrakanServiceFee (berjenjang, DIKUNCI Riki 9 Des 02:07 WIB)', () {
    test('sewa s.d. Rp500.000 -> Rp20.000', () {
      expect(kontrakanServiceFee(100000), 20000);
      expect(kontrakanServiceFee(500000), 20000);
    });

    test('Rp500.001–Rp1.000.000 -> Rp30.000', () {
      expect(kontrakanServiceFee(500001), 30000);
      expect(kontrakanServiceFee(750000), 30000);
      expect(kontrakanServiceFee(1000000), 30000);
    });

    test('di atas Rp1.000.000 -> Rp50.000', () {
      expect(kontrakanServiceFee(1000001), 50000);
      expect(kontrakanServiceFee(2000000), 50000);
    });
  });

  group('kontrakanOwnerAmount', () {
    test('pemilik terima sewa dikurangi fee (contoh panduan: 750.000 -> 720.000)', () {
      expect(kontrakanOwnerAmount(750000), 720000);
      expect(kontrakanOwnerAmount(500000), 480000);
      expect(kontrakanOwnerAmount(800000), 770000);
    });
  });

  group('kontrakanStatusLabel', () {
    test('semua status punya label Indonesia', () {
      for (final status in [
        'menunggu_bayar',
        'menunggu_konfirmasi',
        'menunggu_survei',
        'deal',
        'survei_tidak_cocok',
        'refund',
        'dana_diteruskan',
        'batal',
      ]) {
        expect(kontrakanStatusLabel(status), isNot(status));
        expect(kontrakanStatusLabel(status), isNotEmpty);
      }
    });

    test('status tidak dikenal dikembalikan apa adanya', () {
      expect(kontrakanStatusLabel('aneh'), 'aneh');
    });
  });

  group('kontrakanFlowLabel', () {
    test('survey = Survei dulu, direct = Bayar langsung', () {
      expect(kontrakanFlowLabel('survey'), 'Survei dulu');
      expect(kontrakanFlowLabel('direct'), 'Bayar langsung');
    });
  });

  group('kontrakanIsFinalStatus', () {
    test('refund, dana_diteruskan, batal = akhir', () {
      expect(kontrakanIsFinalStatus('refund'), isTrue);
      expect(kontrakanIsFinalStatus('dana_diteruskan'), isTrue);
      expect(kontrakanIsFinalStatus('batal'), isTrue);
      expect(kontrakanIsFinalStatus('deal'), isFalse);
      expect(kontrakanIsFinalStatus('menunggu_bayar'), isFalse);
    });
  });

  group('kontrakanRenterActions', () {
    test('menunggu_bayar: bayar + batal', () {
      expect(
        kontrakanRenterActions('menunggu_bayar'),
        ['bayar', 'batal'],
      );
    });

    test('menunggu_survei: deal + survei_tidak_cocok', () {
      expect(
        kontrakanRenterActions('menunggu_survei'),
        ['deal', 'survei_tidak_cocok'],
      );
    });

    test('status lain: tidak ada aksi penyewa', () {
      expect(kontrakanRenterActions('deal'), isEmpty);
      expect(kontrakanRenterActions('refund'), isEmpty);
      expect(kontrakanRenterActions('menunggu_konfirmasi'), isEmpty);
    });
  });

  group('kontrakanAdminActions', () {
    test('menunggu_konfirmasi: ikut alur (survei vs langsung)', () {
      expect(
        kontrakanAdminActions('menunggu_konfirmasi', 'survey'),
        ['konfirmasi_survei'],
      );
      expect(
        kontrakanAdminActions('menunggu_konfirmasi', 'direct'),
        ['konfirmasi_deal'],
      );
    });

    test('survei_tidak_cocok: refund; deal: dana_diteruskan', () {
      expect(
        kontrakanAdminActions('survei_tidak_cocok', 'survey'),
        ['refund'],
      );
      expect(
        kontrakanAdminActions('deal', 'survey'),
        ['dana_diteruskan'],
      );
    });

    test('status lain: tidak ada aksi admin', () {
      expect(kontrakanAdminActions('menunggu_bayar', 'survey'), isEmpty);
      expect(kontrakanAdminActions('refund', 'survey'), isEmpty);
    });
  });
}
