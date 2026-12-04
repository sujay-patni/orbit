import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/core/design_system/display/money_text.dart';
import 'package:orbit/core/design_system/format/orbit_number_format.dart';
import 'package:orbit/core/design_system/page_frame.dart';
import 'package:orbit/core/theme/theme.dart';

void main() {
  const format = OrbitNumberFormat(grouping: OrbitDigitGrouping.thousands);

  testWidgets('amounts keep their last digits and expose the full value to accessibility', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: orbitTheme(brightness: Brightness.light),
        home: const Scaffold(
          body: SizedBox(
            width: 100,
            child: MoneyText(
              -12345678901234,
              currency: 'EUR',
              currencySymbol: '€',
              format: format,
            ),
          ),
        ),
      ),
    );

    final text = tester.widget<Text>(find.byType(Text));
    expect(text.data, startsWith('−…'));
    expect(text.data, endsWith('012.34'));
    expect(text.maxLines, 1);
    expect(find.bySemanticsLabel('EUR −123,456,789,012.34'), findsOneWidget);
  });

  testWidgets('privacy removes the amount from both the visual and accessibility trees', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: AmountPrivacy(
            hidden: true,
            enabled: true,
            toggle: () {},
            child: const MoneyText(1250, currency: 'EUR', format: format),
          ),
        ),
      ),
    );

    expect(find.text(AmountPrivacy.placeholder), findsOneWidget);
    expect(find.bySemanticsLabel('Hidden amount'), findsOneWidget);
    expect(find.bySemanticsLabel('EUR 12.50'), findsNothing);
  });
}
