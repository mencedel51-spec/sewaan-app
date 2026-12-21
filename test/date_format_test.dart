import 'package:flutter_test/flutter_test.dart';
import 'package:sewaan/core/app_update.dart';
import 'package:sewaan/core/date_format.dart';
import 'package:sewaan/core/gender_match.dart';
import 'package:sewaan/data/repositories/payout_repository.dart';
import 'package:sewaan/features/booking/cash_confirmation_section.dart';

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

    test('validasi rekening pencairan', () {
      expect(
        validatePayoutAccount(
          providerName: 'DANA',
          accountNumber: '081234567890',
          accountName: 'Riki Saputra',
        ),
        isNull,
      );
      expect(
        validatePayoutAccount(
          providerName: '',
          accountNumber: '081234567890',
          accountName: 'Riki Saputra',
        ),
        isNotNull,
      );
      expect(
        validatePayoutAccount(
          providerName: 'BCA',
          accountNumber: '123',
          accountName: 'Riki Saputra',
        ),
        isNotNull,
      );
    });

    test('label konfirmasi tunai dua pihak', () {
      const belum = CashPaymentState(status: 'unpaid');
      expect(
        cashConfirmationLabel(isPartner: true, state: belum),
        'Belum ada konfirmasi tunai',
      );
      final mitraSaja = CashPaymentState(
        status: 'unpaid',
        partnerConfirmedAt: DateTime(2026, 12, 11, 22),
      );
      expect(
        cashConfirmationLabel(isPartner: true, state: mitraSaja),
        'Menunggu konfirmasi pelanggan',
      );
      expect(
        cashConfirmationLabel(isPartner: false, state: mitraSaja),
        contains('Mitra menyatakan'),
      );
      final lunas = CashPaymentState(
        status: 'paid',
        paidAt: DateTime(2026, 12, 11, 22),
      );
      expect(
        cashConfirmationLabel(isPartner: true, state: lunas),
        startsWith('Lunas'),
      );
    });

    test('pengingat pembaruan: baseline tidak palsu, wajib, per hari',
        () {
      final now = DateTime(2026, 12, 12, 8);
      expect(
        shouldShowUpdateNotice(
          currentBuild: 2,
          latestBuild: 2,
          mandatory: false,
          lastDismissedAt: null,
          now: now,
        ),
        isFalse,
      );
      expect(
        shouldShowUpdateNotice(
          currentBuild: 2,
          latestBuild: 3,
          mandatory: false,
          lastDismissedAt: null,
          now: now,
        ),
        isTrue,
      );
      expect(
        shouldShowUpdateNotice(
          currentBuild: 2,
          latestBuild: 3,
          mandatory: false,
          lastDismissedAt: now.subtract(const Duration(hours: 2)),
          now: now,
        ),
        isFalse,
      );
      expect(
        shouldShowUpdateNotice(
          currentBuild: 2,
          latestBuild: 3,
          mandatory: true,
          lastDismissedAt: now,
          now: now,
        ),
        isTrue,
      );
    });

    test('pencocokan gender urut otomatis', () {
      // Sistem mencocokkan gender mitra = pelanggan (21 Des 2026);
      // mitra tidak memilih menerima gender apa.
      expect(
        genderMatches(customerGender: 'female', partnerGender: 'female'),
        isTrue,
      );
      expect(
        genderMatches(customerGender: 'male', partnerGender: 'female'),
        isFalse,
      );
      expect(
        genderMatches(customerGender: 'male', partnerGender: 'male'),
        isTrue,
      );
      expect(
        genderMatches(customerGender: null, partnerGender: 'female'),
        isFalse,
      );
      expect(
        genderMatches(customerGender: 'female', partnerGender: null),
        isFalse,
      );
      expect(partnerGenderLabel('female'), 'Mitra perempuan');
      expect(partnerGenderLabel(null), isNull);
    });

    test('zona waktu Indonesia', () {
      expect(zonaWaktuIndonesia(const Duration(hours: 7)), 'WIB');
      expect(zonaWaktuIndonesia(const Duration(hours: 8)), 'WITA');
      expect(zonaWaktuIndonesia(const Duration(hours: 9)), 'WIT');
    });
  });
}
