// Ronde 15 Des 2026 — lima tugas: galeri, pembatalan beralasan +
// bentrok, foto sebelum/sesudah + tanda tangan, struk digital,
// jam kerja mitra. Logika murni + kunci isi migrasi 0063.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sewaan/data/models/booking.dart';
import 'package:sewaan/data/models/partner.dart';
import 'package:sewaan/features/booking/completion_page.dart';
import 'package:sewaan/features/booking/receipt_page.dart';
import 'package:sewaan/features/partner/partner_gallery_section.dart';
import 'package:sewaan/features/partner/reject_reason.dart';

void main() {
  group('Pembatalan beralasan', () {
    test('pilihan terkunci persis', () {
      expect(partnerCancelReasons, [
        'Jadwal bentrok',
        'Alamat tidak ditemukan',
        'Pelanggan tidak bisa dihubungi',
        'Lainnya',
      ]);
    });

    test('kategori di depan + keterangan + usulan jadwal ulang', () {
      expect(
        composeCancelReason(
          category: 'Jadwal bentrok',
          detail: 'ada pesanan lain',
          rescheduleProposal: 'besok jam 09.00',
        ),
        'Jadwal bentrok — ada pesanan lain — '
        'Usulan jadwal ulang: besok jam 09.00',
      );
      expect(
        composeCancelReason(category: 'Alamat tidak ditemukan'),
        'Alamat tidak ditemukan',
      );
    });

    test('transitionNote cancelled wajib alasan', () {
      expect(
        transitionNote(toStatus: 'cancelled', reason: 'Jadwal bentrok'),
        'Jadwal bentrok',
      );
      expect(() => transitionNote(toStatus: 'cancelled'), throwsArgumentError);
    });
  });

  group('Foto sebelum/sesudah + tanda tangan', () {
    test('path bucket privat per pesanan', () {
      expect(
        completionPhotoPath(
          bookingId: 'abc',
          kind: 'sebelum',
          timestampMs: 123,
          ext: 'jpg',
        ),
        'abc/sebelum_123.jpg',
      );
    });

    test('kelengkapan bukti', () {
      expect(
        completionReady(
          hasBefore: true,
          hasAfter: true,
          hasPartnerSignature: true,
          hasCustomerSignature: true,
          refusalReason: '',
        ),
        isTrue,
      );
      // Pelanggan menolak tanda tangan + alasan = boleh (tinjau admin).
      expect(
        completionReady(
          hasBefore: true,
          hasAfter: true,
          hasPartnerSignature: true,
          hasCustomerSignature: false,
          refusalReason: 'buru-buru pergi',
        ),
        isTrue,
      );
      expect(
        completionReady(
          hasBefore: true,
          hasAfter: false,
          hasPartnerSignature: true,
          hasCustomerSignature: true,
          refusalReason: '',
        ),
        isFalse,
      );
      expect(
        completionReady(
          hasBefore: true,
          hasAfter: true,
          hasPartnerSignature: false,
          hasCustomerSignature: true,
          refusalReason: '',
        ),
        isFalse,
      );
      expect(
        completionReady(
          hasBefore: true,
          hasAfter: true,
          hasPartnerSignature: true,
          hasCustomerSignature: false,
          refusalReason: '  ',
        ),
        isFalse,
      );
    });
  });

  group('Galeri hasil kerja', () {
    test('path folder pengguna sendiri', () {
      expect(
        galleryPhotoPath(userId: 'uid1', timestampMs: 99, ext: 'png'),
        'uid1/99.png',
      );
    });

    test('model Partner membaca gallery_urls', () {
      final p = Partner.fromJson({
        'id': 'p1',
        'display_name': 'Kang Urut',
        'gallery_urls': ['https://x/1.jpg', ''],
      });
      expect(p.galleryUrls, ['https://x/1.jpg']);
      final kosong = Partner.fromJson({'id': 'p2', 'display_name': 'A'});
      expect(kosong.galleryUrls, isEmpty);
    });
  });

  group('Struk digital', () {
    Booking booking() => Booking(
      id: 'b1',
      bookingCode: 'SWN-20261215-0001',
      customerId: 'c1',
      partnerId: 'p1',
      partnerServiceId: 's1',
      addressSnapshot: 'Kampung Sewan',
      scheduledAt: DateTime(2026, 12, 15, 9),
      status: 'completed',
      servicePrice: 100000,
      serviceFee: 2000,
      totalPrice: 102000,
      commissionAmount: 0,
      partnerAmount: 102000,
      quantity: 1,
      paymentMethod: 'cash',
      createdAt: DateTime(2026, 12, 15, 8),
      completedAt: DateTime(2026, 12, 15, 11),
    );

    test('isi struk lengkap + LUNAS + garansi', () {
      final text = receiptText(
        booking: booking(),
        partnerName: 'Kang Urut',
        serviceName: 'Urut/Pijit',
        isPaid: true,
        paidAt: DateTime(2026, 12, 15, 11, 5),
      );
      expect(text, contains('SWN-20261215-0001'));
      expect(text, contains('Kang Urut'));
      expect(text, contains('Urut/Pijit'));
      expect(text, contains('Rp 100.000'));
      expect(text, contains('Rp 2.000'));
      expect(text, contains('Rp 102.000'));
      expect(text, contains('Tunai'));
      expect(text, contains('LUNAS'));
      expect(text, contains('Garansi 7 hari'));
    });

    test('belum lunas tampil jelas', () {
      final text = receiptText(
        booking: booking(),
        partnerName: 'Kang Urut',
        serviceName: 'Urut/Pijit',
        isPaid: false,
      );
      expect(text, contains('BELUM LUNAS'));
    });
  });

  group('Migrasi 0063 terkunci', () {
    final sql = File('supabase/migrations/0063_lima_tugas_ronde3.sql')
        .readAsStringSync();

    test('view menambah work_hours + gallery_urls di akhir', () {
      expect(sql, contains('work_hours,\n  gallery_urls'));
    });

    test('bucket galeri publik folder sendiri + foto privat pihak', () {
      expect(sql, contains("'partner_gallery', 'partner_gallery', true"));
      expect(sql, contains("'booking_photos', 'booking_photos', false"));
      expect(sql, contains('booking_photos_read_parties'));
    });

    test('gerbang completed + bentrok + batal mitra', () {
      expect(sql, contains('booking_completions'));
      expect(sql, contains('foto sebelum, foto sesudah, dan tanda tangan'));
      expect(sql, contains('booking_conflict_proven'));
      expect(sql, contains('cancel_needs_admin_review'));
      expect(sql, contains('pembatalan oleh mitra wajib disertai alasan'));
    });
  });
}
