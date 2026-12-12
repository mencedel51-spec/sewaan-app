import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sewaan/widgets/partner_avatar.dart';

void main() {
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
