import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sewaan/app/theme.dart';
import 'package:sewaan/widgets/creator_supporter_card.dart';
import 'package:sewaan/widgets/guarantee_banner.dart';

void main() {
  for (final dark in [false, true]) {
    testWidgets('kartu kreator + garansi ringkas mode ${dark ? 'gelap' : 'terang'}',
        (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: dark ? SewaanTheme.dark : SewaanTheme.light,
          home: const Scaffold(
            body: Column(
              children: [GuaranteeBanner(), CreatorSupporterCard()],
            ),
          ),
        ),
      );
      expect(find.text('ibas1986'), findsOneWidget);
      expect(find.text('Lihat TikTok'), findsOneWidget);
      expect(
        tester.getSize(find.byType(CreatorSupporterCard)).height,
        lessThan(110),
      );
      expect(
        tester.getSize(find.byType(GuaranteeBanner)).height,
        lessThan(80),
      );
    });
  }
}
