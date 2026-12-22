import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sewaan/widgets/partner_avatar.dart';

void main() {
  test('ganti foto selalu memakai path baru agar cache tidak basi', () {
    final first = newAvatarPath(
      'user-1',
      DateTime.fromMillisecondsSinceEpoch(1000),
    );
    final second = newAvatarPath(
      'user-1',
      DateTime.fromMillisecondsSinceEpoch(2000),
    );
    expect(first, 'user-1/avatar-1000.jpg');
    expect(second, 'user-1/avatar-2000.jpg');
    expect(second, isNot(first));
  });

  testWidgets('tanpa foto: inisial nama lingkaran emerald',
      (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(body: PartnerAvatar(name: 'Budi')),
      ),
    );
    expect(find.text('B'), findsOneWidget);
    final avatar = tester.widget<CircleAvatar>(find.byType(CircleAvatar));
    expect(avatar.backgroundColor, const Color(0xFF006B4F));
    expect(avatar.backgroundImage, isNull);
  });
}
