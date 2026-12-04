import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/core/preferences/settings.dart';
import 'package:orbit/core/theme/theme.dart';
import 'package:orbit/shared/ledger/domain/models.dart';

import '../../more/more_test_host.dart';

final nextDate = DateTime(2099, 11, 5).millisecondsSinceEpoch;
const cash = Account(
  id: 'cash',
  name: 'Cash',
  groupId: 'g',
  currency: 'INR',
  hidden: false,
  sortOrder: 0,
);
const bank = Account(
  id: 'bank',
  name: 'Bank',
  groupId: 'g',
  currency: 'INR',
  hidden: false,
  sortOrder: 1,
);
const group = AccountGroup(
  id: 'g',
  name: 'Cash',
  kind: GroupKind.cash,
  sortOrder: 0,
);
Recurring recurring(
  String id, {
  String type = TxType.expense,
  int amount = 100,
  String? currency,
  String note = '',
  bool active = true,
}) => Recurring(
  id: id,
  type: type,
  accountId: 'cash',
  toAccountId: type == TxType.transfer ? 'bank' : null,
  amount: amount,
  note: note,
  frequency: Frequency.monthly,
  nextDate: nextDate,
  active: active,
  currency: currency,
);

void main() {
  late MoreTestHost host;
  setUp(() => host = MoreTestHost());

  testWidgets(
    'empty Repeats keeps timing, tabs and Back; timing choice persists',
    (t) async {
      await host.boot(t, route: 'repeats');
      expect(find.text('Repeat Setting'), findsOneWidget);
      expect(find.text('On the date'), findsOneWidget);
      expect(find.text('Income'), findsNothing);
      expect(find.text('Expenses'), findsNothing);
      expect(find.text('Money'), findsOneWidget);
      await t.tap(find.text('Timing of reflection'));
      await host.settle(t);
      await t.tap(find.text('On the first day of every month'));
      await host.settle(t);
      expect(
        host.store.state.settings.repeatTiming,
        Settings.repeatFirstOfMonth,
      );
      expect(
        (await t.runAsync(host.runtime.settingsStore.load))!.repeatTiming,
        Settings.repeatFirstOfMonth,
      );
      await t.tap(find.byTooltip('Back'));
      await host.settle(t);
      expect(host.nav.current, 'more');
      await host.close(t);
    },
  );

  testWidgets(
    'groups active totals in main currency, rows retain source amounts, next date and inactive schedules',
    (t) async {
      await host.boot(
        t,
        route: 'repeats',
        accounts: [cash, bank],
        groups: [group],
        recurring: [
          recurring(
            'salary',
            type: TxType.income,
            amount: 5000,
            note: 'Salary',
          ),
          recurring('foreign', currency: 'USD', note: 'Foreign subscription'),
          recurring('inactive', amount: 999, note: 'Paused', active: false),
          recurring('move', type: TxType.transfer, amount: 200),
        ],
      );
      expect(find.text('₹50.00'), findsNWidgets(2));
      expect(find.text('₹85.00'), findsOneWidget);
      expect(find.text('\$1.00'), findsOneWidget);
      expect(find.text('₹9.99'), findsOneWidget);
      expect(find.text('Paused'), findsOneWidget);
      expect(find.text('05/11/2099'), findsNWidgets(4));
      expect(find.text('Every Month'), findsNWidgets(4));
      expect(find.text('Cash → Bank'), findsOneWidget);
      final incomeY = t.getTopLeft(find.text('Income')).dy;
      final expenseY = t.getTopLeft(find.text('Expenses')).dy;
      expect(incomeY, lessThan(expenseY));
      await host.close(t);
    },
  );

  testWidgets('hidden mode masks group totals and all row currencies', (
    t,
  ) async {
    await host.boot(
      t,
      route: 'repeats',
      hidden: true,
      accounts: [cash],
      groups: [group],
      recurring: [recurring('r', currency: 'USD', note: 'Subscription')],
    );
    expect(find.text('••••'), findsNWidgets(2));
    expect(find.text('\$1.00'), findsNothing);
    expect(find.text('₹85.00'), findsNothing);
    expect(find.text('Subscription'), findsOneWidget);
    await host.close(t);
  });

  testWidgets(
    'new and existing recurring rows use exact M2 presets with encoded IDs',
    (t) async {
      await host.boot(
        t,
        route: 'repeats',
        accounts: [cash],
        groups: [group],
        recurring: [recurring('a/b & c', note: 'Rent')],
      );
      await t.tap(find.byTooltip('Add recurring entry'));
      await host.settle(t);
      expect(Uri.parse(host.nav.current).path, 'edit/new');
      expect(Uri.parse(host.nav.current).queryParameters, {'preset': 'repeat'});
      host.nav.key.currentState!.pop();
      await host.settle(t);
      await t.tap(find.text('Rent'));
      await host.settle(t);
      expect(Uri.parse(host.nav.current).queryParameters, {
        'preset': 'rec:a/b & c',
      });
      await host.close(t);
    },
  );

  testWidgets(
    'delete selection toggles, cancels and deletes only selected schedules, then restores row navigation',
    (t) async {
      await host.boot(
        t,
        route: 'repeats',
        accounts: [cash],
        groups: [group],
        recurring: [
          recurring('a', note: 'Rent'),
          recurring('b', note: 'Bills'),
        ],
      );
      await t.tap(find.byTooltip('Delete recurring entries'));
      await host.settle(t);
      await t.tap(find.text('Rent'));
      await host.settle(t);
      expect(host.nav.current, 'repeats');
      await t.tap(find.byTooltip('Delete recurring entries'));
      await host.settle(t);
      expect(find.text('Delete selected recurring entries?'), findsOneWidget);
      await t.tap(find.text('Cancel'));
      await host.settle(t);
      expect(find.text('Rent'), findsOneWidget);
      await t.tap(find.byTooltip('Delete recurring entries'));
      await host.settle(t);
      await t.tap(find.text('Delete'));
      await host.settle(t);
      expect(host.store.state.recurring.map((r) => r.id), ['b']);
      expect(
        (await t.runAsync(host.store.dao.snapshot))!.recurring.map((r) => r.id),
        ['b'],
      );
      await t.tap(find.text('Bills'));
      await host.settle(t);
      expect(Uri.parse(host.nav.current).queryParameters, {'preset': 'rec:b'});
      await host.close(t);
    },
  );

  testWidgets(
    'delete action exits an empty selection and Back leaves an active selection',
    (t) async {
      await host.boot(
        t,
        route: 'repeats',
        accounts: [cash],
        groups: [group],
        recurring: [recurring('a', note: 'Rent')],
      );
      await t.tap(find.byTooltip('Delete recurring entries'));
      await host.settle(t);
      await t.tap(find.byTooltip('Delete recurring entries'));
      await host.settle(t);
      await t.tap(find.text('Rent'));
      await host.settle(t);
      expect(Uri.parse(host.nav.current).queryParameters, {'preset': 'rec:a'});
      host.nav.key.currentState!.pop();
      await host.settle(t);
      await t.tap(find.byTooltip('Delete recurring entries'));
      await host.settle(t);
      await t.tap(find.text('Rent'));
      await host.settle(t);
      await t.tap(find.byTooltip('Back'));
      await host.settle(t);
      expect(host.nav.current, 'more');
      expect(host.store.state.recurring, hasLength(1));
      await host.close(t);
    },
  );

  double contrast(Color a, Color b) {
    final x = a.computeLuminance(), y = b.computeLuminance();
    return ((x > y ? x : y) + 0.05) / ((x > y ? y : x) + 0.05);
  }

  for (final brightness in Brightness.values) {
    testWidgets('type headers use the theme surface in ${brightness.name} theme', (t) async {
      final theme = orbitTheme(brightness: brightness);
      await host.boot(
        t,
        route: 'repeats',
        accounts: [cash, bank],
        groups: [group],
        recurring: [
          recurring('rent'),
          recurring('pay', type: TxType.income, amount: 5000),
        ],
        theme: theme,
      );
      for (final (type, name) in const [(TxType.expense, 'Expenses'), (TxType.income, 'Income')]) {
        final header = find.byKey(ValueKey('repeat-group:$type'));
        final fill = t.widget<Container>(header).color!;
        expect(fill, theme.colorScheme.surfaceContainerLow);
        final label = t.widget<RichText>(
          find.descendant(
            of: find.descendant(of: header, matching: find.text(name)),
            matching: find.byType(RichText),
          ),
        );
        expect(contrast(label.text.style!.color!, fill), greaterThanOrEqualTo(4.5));
      }
      expect(find.byKey(const ValueKey('repeat-group:${TxType.transfer}')), findsNothing);
      if (brightness == Brightness.dark) {
        expect(t.widget<Container>(find.byKey(const ValueKey('repeat-group:${TxType.expense}'))).color, Palette.card);
      }
      await host.close(t);
    });
  }

  List<Text> rowTexts(WidgetTester t, String id) =>
      t.widgetList<Text>(find.descendant(of: find.byKey(ValueKey(id)), matching: find.byType(Text))).toList();

  for (final brightness in Brightness.values) {
    testWidgets('repeat rows, amounts and selection use theme roles in ${brightness.name} theme', (t) async {
      final theme = orbitTheme(brightness: brightness);
      final scheme = theme.colorScheme;
      final tokens = theme.extension<OrbitTokens>()!;
      final light = brightness == Brightness.light;
      await host.boot(
        t,
        route: 'repeats',
        accounts: [cash, bank],
        groups: [group],
        recurring: [
          recurring('rent', amount: 25000),
          recurring('pay', type: TxType.income, amount: 500000, note: 'Synthetic salary'),
          recurring('gym', amount: 1500, active: false),
        ],
        theme: theme,
      );
      final page = scheme.surface;

      // Active, no note: date · frequency · main line · amount.
      final rent = rowTexts(t, 'rent');
      expect(rent, hasLength(4));
      expect(rent[1].style?.color, scheme.onSurfaceVariant);
      expect(rent[2].style?.color, scheme.onSurface);
      expect(rent[3].style?.color, tokens.expense);
      // With a note: the references line sits under it.
      final pay = rowTexts(t, 'pay');
      expect(pay, hasLength(5));
      expect(pay[2].style?.color, scheme.onSurface);
      expect(pay[3].style?.color, scheme.onSurfaceVariant);
      expect(pay[4].style?.color, tokens.income);
      // Paused: outline (D-r3-1).
      final gym = rowTexts(t, 'gym');
      expect(gym[2].style?.color, scheme.outline);
      for (final c in [rent[1], rent[2], rent[3], pay[3], pay[4]]) {
        expect(contrast(c.style!.color!, page), greaterThanOrEqualTo(4.5), reason: c.data);
      }
      expect(contrast(gym[2].style!.color!, page), greaterThanOrEqualTo(3));
      final expenseTotal = t.widget<Text>(
        find.descendant(
          of: find.byKey(const ValueKey('repeat-group:${TxType.expense}')),
          matching: find.text('₹250.00'),
        ),
      );
      expect(expenseTotal.style?.color, tokens.expense);
      if (!light) {
        expect(rent[1].style?.color, Palette.textDim);
        expect(rent[2].style?.color, Palette.text);
        expect(rent[3].style?.color, MoneyColors.expense);
        expect(pay[4].style?.color, MoneyColors.income);
        expect(gym[2].style?.color, Palette.controlOutline);
      }

      // Selection fill keeps the row's text readable.
      await t.tap(find.byTooltip('Delete recurring entries'));
      await host.settle(t);
      await t.tap(find.byKey(const ValueKey('rent')));
      await host.settle(t);
      final fill = t
          .widget<Container>(
            find.descendant(of: find.byKey(const ValueKey('rent')), matching: find.byType(Container)).first,
          )
          .color!;
      expect(fill, scheme.primaryContainer);
      if (!light) expect(fill, Palette.selectedSurface);
      final selected = rowTexts(t, 'rent');
      for (final c in [selected[1], selected[2], selected[3]]) {
        expect(contrast(c.style!.color!, fill), greaterThanOrEqualTo(4.5), reason: c.data);
      }
      expect(host.store.state.recurring, hasLength(3));
      await host.close(t);
    });
  }

  for (final brightness in Brightness.values) {
    testWidgets('Repeats timing value and Delete label use theme roles in ${brightness.name} theme', (t) async {
      final theme = orbitTheme(brightness: brightness);
      final scheme = theme.colorScheme;
      final dark = brightness == Brightness.dark;
      await host.boot(
        t,
        route: 'repeats',
        accounts: [cash, bank],
        groups: [group],
        recurring: [recurring('rent', amount: 25000)],
        theme: theme,
      );
      final timing = t.widget<Text>(find.text('On the date'));
      expect(timing.style?.color, scheme.onSurfaceVariant);
      expect(contrast(timing.style!.color!, scheme.surface), greaterThanOrEqualTo(4.5));
      if (dark) expect(timing.style?.color, Palette.textDim);

      await t.tap(find.byTooltip('Delete recurring entries'));
      await host.settle(t);
      await t.tap(find.byKey(const ValueKey('rent')));
      await host.settle(t);
      await t.tap(find.byTooltip('Delete recurring entries'));
      await t.pumpAndSettle();
      final delete = t.widget<Text>(find.descendant(of: find.byType(AlertDialog), matching: find.text('Delete')));
      final dialog = t.widget<Material>(
        find.descendant(of: find.byType(AlertDialog), matching: find.byType(Material)).first,
      );
      expect(delete.style?.color, scheme.error);
      expect(contrast(delete.style!.color!, dialog.color!), greaterThanOrEqualTo(4.5));
      if (dark) expect(delete.style?.color, MoneyColors.expense);
      await t.tap(find.widgetWithText(TextButton, 'Cancel'));
      await host.settle(t);
      expect(host.store.state.recurring, hasLength(1));
      await host.close(t);
    });
  }
}
