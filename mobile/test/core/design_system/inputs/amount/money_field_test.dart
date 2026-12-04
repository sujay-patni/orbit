import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/core/design_system/design_system.dart';
import 'package:orbit/core/theme/theme.dart';

import '../../../../support/orbit_guidelines.dart';

const _eur = CurrencyOption('EUR', '€');

Widget _host(Widget child, {Brightness brightness = Brightness.dark, double textScale = 1}) => MaterialApp(
  theme: orbitTheme(brightness: brightness),
  builder: (context, home) => OrbitFormat.forCurrency(
    baseCurrency: 'EUR',
    child: MediaQuery.withClampedTextScaling(minScaleFactor: textScale, maxScaleFactor: textScale, child: home!),
  ),
  home: Scaffold(
    body: Column(
      children: [
        child,
        const TextField(key: ValueKey('other')),
      ],
    ),
  ),
);

void main() {
  testWidgets('system keyboard: focusing a saved value selects it so the first digit replaces it', (tester) async {
    final amount = AmountController(initialMinor: 1250);
    addTearDown(amount.dispose);
    final values = <int?>[];
    await tester.pumpWidget(
      _host(MoneyField(controller: amount, label: 'Balance', currency: _eur, onChanged: values.add)),
    );

    final field = find.byType(TextField).first;
    await tester.tap(field);
    await tester.pump();
    final editable = tester.widget<TextField>(field).controller!;
    expect(editable.selection, const TextSelection(baseOffset: 0, extentOffset: 5));
    expect(amount.pristine, isTrue);

    await tester.enterText(field, '7');
    expect(amount.text, '7');
    expect(amount.pristine, isFalse);
    expect(values.last, 700);

    // Leaving the field normalizes the text; coming back re-arms the replace rule.
    await tester.tap(find.byKey(const ValueKey('other')));
    await tester.pump();
    expect(amount.text, '7');
    await tester.tap(field);
    await tester.pump();
    expect(editable.selection, const TextSelection(baseOffset: 0, extentOffset: 1));
  });

  testWidgets('system keyboard: a field with no value is not pristine and accepts digits normally', (
    tester,
  ) async {
    final amount = AmountController();
    addTearDown(amount.dispose);
    await tester.pumpWidget(_host(MoneyField(controller: amount, label: 'Target', currency: _eur)));
    await tester.tap(find.byType(TextField).first);
    await tester.pump();
    expect(amount.pristine, isFalse);
    await tester.enterText(find.byType(TextField).first, '12,5');
    expect(amount.valueMinor, 1250);
  });

  testWidgets('keypad mode opens the shared keypad in a sheet and returns minor units', (tester) async {
    final amount = AmountController(initialMinor: 1250);
    addTearDown(amount.dispose);
    final values = <int?>[];
    await tester.pumpWidget(
      _host(MoneyField(controller: amount, label: 'Fee', currency: _eur, keypad: true, onChanged: values.add)),
    );
    expect(find.text('€ 12.50'), findsOneWidget);

    await tester.tap(find.bySemanticsLabel('Fee, EUR 12.50'));
    await tester.pumpAndSettle();
    await tester.tap(find.bySemanticsLabel('9'));
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();
    expect(values, [900]);
    expect(find.text('€ 9.00'), findsOneWidget);
  });

  testWidgets('keypad mode: reopening the keypad after an edit replaces the value without a build error', (
    tester,
  ) async {
    final amount = AmountController(initialMinor: 1250);
    addTearDown(amount.dispose);
    await tester.pumpWidget(_host(MoneyField(controller: amount, label: 'Fee', currency: _eur, keypad: true)));
    for (final digit in ['9', '4']) {
      await tester.tap(find.byType(InkWell).first);
      await tester.pumpAndSettle();
      await tester.tap(find.bySemanticsLabel(digit));
      await tester.tap(find.text('Done'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    }
    expect(amount.valueMinor, 400); // the second opening is pristine again: 4 replaced 9
    expect(find.text('€ 4.00'), findsOneWidget);
  });

  testWidgets('shows a validation message and meets guidelines at 360 dp and 200% text', (tester) async {
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final amount = AmountController(initialMinor: 123456789012);
    addTearDown(amount.dispose);
    for (final brightness in Brightness.values) {
      for (final keypad in [false, true]) {
        await tester.pumpWidget(
          _host(
            MoneyField(
              controller: amount,
              label: 'Opening balance',
              currency: _eur,
              keypad: keypad,
              error: 'Enter an amount',
            ),
            brightness: brightness,
            textScale: 2,
          ),
        );
        expect(tester.takeException(), isNull);
        expect(find.bySemanticsLabel('Enter an amount'), findsOneWidget);
        await expectMeetsOrbitGuidelines(tester);
      }
    }
  });
}
