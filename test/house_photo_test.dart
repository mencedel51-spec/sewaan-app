import 'package:flutter_test/flutter_test.dart';
import 'package:sewaan/features/booking/house_photo.dart';

void main() {
  group('safeHousePhotoExtension (Phase 21)', () {
    test('ekstensi foto yang diizinkan dipertahankan', () {
      expect(safeHousePhotoExtension('/a/foto.jpg'), 'jpg');
      expect(safeHousePhotoExtension('/a/foto.JPEG'), 'jpeg');
      expect(safeHousePhotoExtension('/a/foto.png'), 'png');
      expect(safeHousePhotoExtension('/a/foto.webp'), 'webp');
    });

    test('ekstensi lain -> jpg', () {
      expect(safeHousePhotoExtension('/a/foto.gif'), 'jpg');
      expect(safeHousePhotoExtension('/a/foto'), 'jpg');
    });
  });

  group('housePhotoPath (Phase 21)', () {
    test('format <uid>/<timestamp>.<ext>', () {
      expect(
        housePhotoPath(
          userId: 'uid-1',
          timestampMs: 1796925393181,
          ext: 'jpg',
        ),
        'uid-1/1796925393181.jpg',
      );
    });

    test('nama bucket benar', () {
      expect(housePhotoBucket, 'booking_house_photos');
    });
  });
}
