import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/core/design_system/design_system.dart';
import 'package:orbit/core/theme/theme.dart';

import '../../../../support/orbit_guidelines.dart';

const _eur = CurrencyOption('EUR', '€');
const _usd = CurrencyOption('USD', r'$');

Widget _host(
  Widget child, {
  Brightness brightness = Brightness.dark,
  double textScale = 1,
  String currency = 'EUR',
}) => MaterialApp(
  theme: orbitTheme(brightness: brightness),
  builder: (context, home) => OrbitFormat.forCurrency(
    baseCurrency: currency,
    child: MediaQuery.withClampedTextScaling(minScaleFactor: textScale, maxScaleFactor: textScale, child: home!),
  ),
  home: Scaffold(
    body: Align(alignment: Alignment.bottomCenter, child: child),
  ),
);

Future<void> _press(WidgetTester tester, String label) async {
  await tester.tap(find.bySemanticsLabel(label));
  await tester.pump();
}

void main() {
  testWidgets('cases A and C: first delete clears a saved amount, then keys edit, reopening re-arms', (tester) async {
    final amount = AmountController(initialMinor: 125000);
    addTearDown(amount.dispose);
    Widget keypad() => AmountKeypad(controller: amount, currency: _eur, onDone: () {});

    await tester.pumpWidget(_host(keypad()));
    expect(amount.pristine, isTrue);
    expect(find.text('1,250'), findsOneWidget);

    await _press(tester, 'Delete');
    expect(amount.text, '');
    for (final key in ['7', '3']) {
      await _press(tester, key);
    }
    await _press(tester, 'Delete');
    expect(amount.text, '7');

    // Close and open again: the value is pristine again.
    await tester.pumpWidget(_host(const SizedBox()));
    await tester.pumpWidget(_host(keypad()));
    expect(amount.pristine, isTrue);
    await _press(tester, 'Delete');
    expect(amount.text, '');
  });

  testWidgets('case B: the first digit replaces a two-decimal saved amount', (tester) async {
    final amount = AmountController(initialMinor: 1250);
    addTearDown(amount.dispose);
    await tester.pumpWidget(_host(AmountKeypad(controller: amount, currency: _eur, onDone: () {})));

    await _press(tester, '5');
    expect(amount.text, '5');
    await _press(tester, 'Double zero');
    expect(amount.text, '500');
  });

  testWidgets('pristine double zero becomes one zero and Done normalizes the value', (tester) async {
    final amount = AmountController(initialMinor: 1250);
    addTearDown(amount.dispose);
    var done = 0;
    await tester.pumpWidget(_host(AmountKeypad(controller: amount, currency: _eur, onDone: () => done++)));

    await _press(tester, 'Double zero');
    expect(amount.text, '0');
    await _press(tester, 'Decimal point');
    await _press(tester, '5');
    await tester.tap(find.text('Done'));
    await tester.pump();
    expect(done, 1);
    expect(amount.text, '0.50');
    expect(amount.valueMinor, 50);
  });

  testWidgets('calculator keeps a pristine value on the first operator and shows the result', (tester) async {
    final amount = AmountController(initialMinor: 125000);
    addTearDown(amount.dispose);
    await tester.pumpWidget(_host(AmountKeypad(controller: amount, currency: _eur, onDone: () {})));

    await _press(tester, 'Calculator');
    await _press(tester, 'Plus');
    await _press(tester, '5');
    expect(amount.text, '1250+5');
    expect(find.text('1,250+5'), findsOneWidget);
    expect(find.text('= 1,255.00'), findsOneWidget);
    await _press(tester, 'Equals');
    expect(amount.text, '1255');
    expect(find.bySemanticsLabel('Calculator'), findsOneWidget, reason: 'Equals returns to the amount keys');
  });

  testWidgets('sign key toggles sign and is disabled when negatives are not allowed', (tester) async {
    final amount = AmountController(initialMinor: 500);
    addTearDown(amount.dispose);
    await tester.pumpWidget(_host(AmountKeypad(controller: amount, currency: _eur, onDone: () {})));
    await _press(tester, 'Change sign');
    expect(amount.text, '−5');
    expect(amount.pristine, isTrue);

    final positive = AmountController(initialMinor: 500);
    addTearDown(positive.dispose);
    await tester.pumpWidget(
      _host(AmountKeypad(controller: positive, currency: _eur, allowNegative: false, onDone: () {})),
    );
    await _press(tester, 'Change sign');
    expect(positive.text, '5');
  });

  testWidgets('currency strip and sheet switch currencies', (tester) async {
    final amount = AmountController();
    addTearDown(amount.dispose);
    final picked = <String>[];
    await tester.pumpWidget(
      _host(
        AmountKeypad(
          controller: amount,
          currency: _eur,
          currencies: const [_eur, _usd],
          onCurrency: (option) => picked.add(option.code),
          onDone: () {},
        ),
      ),
    );
    await tester.tap(find.bySemanticsLabel('USD'));
    await tester.tap(find.byTooltip('Currencies'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('€  EUR'));
    await tester.pumpAndSettle();
    expect(picked, ['USD', 'EUR']);
  });

  testWidgets('grouping follows the scope: Indian for INR, thousands otherwise', (tester) async {
    final amount = AmountController(initialMinor: 1234567800);
    addTearDown(amount.dispose);
    await tester.pumpWidget(
      _host(
        AmountKeypad(controller: amount, currency: const CurrencyOption('INR', '₹'), onDone: () {}),
        currency: 'INR',
      ),
    );
    expect(find.text('1,23,45,678'), findsOneWidget);
    await tester.pumpWidget(_host(AmountKeypad(controller: amount, currency: _eur, onDone: () {})));
    expect(find.text('12,345,678'), findsOneWidget);
  });

  for (final brightness in Brightness.values) {
    testWidgets('meets tap target, label and contrast guidelines at 360 dp and 200% text ($brightness)', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final amount = AmountController(initialMinor: 123456789);
      addTearDown(amount.dispose);
      await tester.pumpWidget(
        _host(
          AmountKeypad(
            controller: amount,
            currency: _eur,
            currencies: const [_eur, _usd],
            onCurrency: (_) {},
            onClose: () {},
            onDone: () {},
          ),
          brightness: brightness,
          textScale: 2,
        ),
      );
      expect(tester.takeException(), isNull);
      await expectMeetsOrbitGuidelines(tester);
    });
  }
}
