import 'package:flutter_test/flutter_test.dart';
import 'package:sewaan/data/models/saved_address.dart';

const String ownerId = 'owner-1';
const String otherId = 'owner-2';

SavedAddress address({
  String id = 'a1',
  String userId = ownerId,
  String label = 'Rumah',
  String addressText = 'Jl. Merdeka No. 10, Yogyakarta',
  String? landmark = 'Sebelah masjid',
  double? lat = -7.7956,
  double? lng = 110.3695,
  bool isDefault = false,
}) {
  return SavedAddress(
    id: id,
    userId: userId,
    label: label,
    address: addressText,
    landmark: landmark,
    lat: lat,
    lng: lng,
    isDefault: isDefault,
  );
}

void main() {
  group('selecting a saved address fills checkout', () {
    test('fills address, landmark, pin and address id', () {
      final fill = address().toCheckoutFill();

      expect(fill.addressId, 'a1');
      expect(fill.address, 'Jl. Merdeka No. 10, Yogyakarta');
      expect(fill.landmark, 'Sebelah masjid');
      expect(fill.lat, -7.7956);
      expect(fill.lng, 110.3695);
      expect(fill.hasPin, isTrue);
    });

    test('an address without a pin still fills address and landmark', () {
      final fill = address(lat: null, lng: null).toCheckoutFill();

      expect(fill.address, 'Jl. Merdeka No. 10, Yogyakarta');
      expect(fill.landmark, 'Sebelah masjid');
      expect(fill.hasPin, isFalse);
    });

    test('an address without a landmark leaves landmark empty', () {
      final fill = address(landmark: null).toCheckoutFill();

      expect(fill.landmark, isNull);
    });
  });

  group('the primary address is used when one exists', () {
    test('returns the primary address even when it is not first', () {
      final addresses = <SavedAddress>[
        address(id: 'a1'),
        address(id: 'a2', label: 'Kantor', isDefault: true),
        address(id: 'a3', label: 'Lainnya'),
      ];

      expect(defaultSavedAddress(addresses)?.id, 'a2');
    });

    test('returns null when no address is primary', () {
      final addresses = <SavedAddress>[address(id: 'a1'), address(id: 'a2')];

      expect(defaultSavedAddress(addresses), isNull);
    });

    test('returns null for an empty list', () {
      expect(defaultSavedAddress(<SavedAddress>[]), isNull);
    });
  });

  group('another customer address does not leak into the list', () {
    test('only the owner addresses are visible', () {
      final all = <SavedAddress>[
        address(id: 'a1'),
        address(id: 'a2', userId: otherId),
        address(id: 'a3'),
      ];

      final visible = addressesVisibleTo(all, ownerId);

      expect(visible.map((a) => a.id).toList(), <String>['a1', 'a3']);
    });

    test('nothing is visible when every address belongs to someone else', () {
      final all = <SavedAddress>[address(id: 'a2', userId: otherId)];

      expect(addressesVisibleTo(all, ownerId), isEmpty);
    });
  });

  group('saved address JSON', () {
    test('round-trips through the addresses table shape', () {
      final json = <String, dynamic>{
        'id': 'a1',
        'user_id': ownerId,
        'label': 'Rumah',
        'address': 'Jl. Merdeka No. 10, Yogyakarta',
        'landmark': 'Sebelah masjid',
        'lat': -7.7956,
        'lng': 110.3695,
        'is_default': true,
        'created_at': '2026-12-09T01:00:00.000Z',
        'updated_at': '2026-12-09T01:00:00.000Z',
      };

      final parsed = SavedAddress.fromJson(json);

      expect(parsed.id, 'a1');
      expect(parsed.userId, ownerId);
      expect(parsed.label, 'Rumah');
      expect(parsed.isDefault, isTrue);
      expect(parsed.hasPin, isTrue);
      expect(parsed.toInsertJson()['landmark'], 'Sebelah masjid');
    });

    test('insert payload omits an empty landmark and missing pin', () {
      final payload = address(landmark: '  ', lat: null, lng: null)
          .toInsertJson();

      expect(payload.containsKey('landmark'), isFalse);
      expect(payload.containsKey('lat'), isFalse);
      expect(payload['user_id'], ownerId);
    });
  });
}
