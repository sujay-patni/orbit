import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/shared/ledger/domain/models.dart';

import '../../more/more_test_host.dart';

void main() {
  late MoreTestHost host;
  setUp(() => host = MoreTestHost());

  Future<void> message(WidgetTester t, Finder action, String text) async {
    await t.tap(action);
    await host.settle(t);
    expect(find.text(text), findsOneWidget);
    await t.tap(find.text('OK'));
    await host.settle(t);
  }

  Future<void> rate(WidgetTester t, String value) async {
    await t.tap(find.text('Exchange rate'));
    await host.settle(t);
    await t.enterText(find.byType(TextField), value);
    await t.pump();
    await t.tap(find.text('OK'));
    await host.settle(t);
  }

  testWidgets(
    'Currencies shows only subcurrencies and the saved rate and name; empty list keeps actions and privacy Back',
    (t) async {
      await host.boot(
        t,
        route: 'currencies',
        currencies: const [],
        hidden: true,
      );
      expect(find.text('Sub Currency Setting'), findsOneWidget);
      expect(find.byType(Checkbox), findsNothing);
      expect(find.byTooltip('Add currency'), findsOneWidget);
      expect(find.text('Money'), findsOneWidget);
      await t.tap(find.byTooltip('Back'));
      await host.settle(t);
      expect(host.nav.current, 'more');
      expect(find.byTooltip('Show amounts'), findsOneWidget);
      await host.close(t);
    },
  );

  testWidgets(
    'unavailable currency operations preserve stored rates and explain the restriction',
    (t) async {
      await host.boot(t, route: 'currencies');
      expect(find.text('USD 1.00  =  INR 85.0'), findsOneWidget);
      expect(find.text('Dollar'), findsOneWidget);
      expect(find.byKey(const ValueKey('INR')), findsNothing);
      await message(
        t,
        find.byTooltip('Add currency'),
        'Adding currencies is not available yet.',
      );
      await message(
        t,
        find.byType(Checkbox),
        'Removing currencies is not available yet.',
      );
      await message(
        t,
        find.bySemanticsLabel('Reorder currencies'),
        'Reordering currencies is not available yet.',
      );
      await message(
        t,
        find.bySemanticsLabel('Update exchange rates'),
        'Automatic rate updates are not available yet. Select a currency to enter its exchange rate.',
      );
      await t.tap(find.text('Dollar'));
      await host.settle(t);
      await message(
        t,
        find.text('Unit position'),
        'Additional unit-position formats are not available yet.',
      );
      await message(
        t,
        find.text('Decimal point'),
        'Additional decimal formats are not available yet.',
      );
      expect(
        host.store.state.currencies.firstWhere((c) => c.code == 'USD').rate,
        85,
      );
      await host.close(t);
    },
  );

  testWidgets(
    'currency rate rejects nonpositive/nonfinite/invalid input, then saves positive decimal without changing metadata',
    (t) async {
      await host.boot(t, route: 'currencies');
      await t.tap(find.bySemanticsLabel('Edit USD'));
      await host.settle(t);
      for (final value in ['0', '-2', 'NaN', 'Infinity', 'invalid']) {
        await rate(t, value);
        await message(
          t,
          find.text('Save'),
          'Enter an exchange rate above zero.',
        );
        expect(find.text('Exchange rate'), findsOneWidget);
      }
      await rate(t, '82.125');
      await t.tap(find.text('Save'));
      await host.settle(t);
      expect(find.text('USD 1.00  =  INR 82.125'), findsOneWidget);
      final saved = (await t.runAsync(host.store.dao.snapshot))!.currencies.firstWhere((c) => c.code == 'USD');
      expect(
        saved,
        const Currency(
          code: 'USD',
          name: 'Dollar',
          symbol: '\$',
          rate: 82.125,
          main: false,
        ),
      );
      await host.close(t);
    },
  );

  testWidgets(
    'Back leaves staged currency editor before leaving the page and discards unsaved changes',
    (t) async {
      await host.boot(t, route: 'currencies');
      await t.tap(find.text('Dollar'));
      await host.settle(t);
      await rate(t, '1.25');
      await t.tap(find.byTooltip('Back'));
      await host.settle(t);
      expect(host.nav.current, 'currencies');
      expect(find.text('USD 1.00  =  INR 85.0'), findsOneWidget);
      await t.tap(find.text('Dollar'));
      await host.settle(t);
      await rate(t, '2.25');
      await host.nav.key.currentState!.maybePop();
      await host.settle(t);
      expect(host.nav.current, 'currencies');
      expect(find.text('USD 1.00  =  INR 85.0'), findsOneWidget);
      await host.nav.key.currentState!.maybePop();
      await host.settle(t);
      expect(host.nav.current, 'more');
      await host.close(t);
    },
  );
}
