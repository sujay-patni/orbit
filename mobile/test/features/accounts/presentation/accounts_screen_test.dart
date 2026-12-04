import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/core/design_system/layout/orbit_section.dart';
import 'package:orbit/core/design_system/page_frame.dart';
import 'package:orbit/core/theme/theme.dart';
import 'package:orbit/features/accounts/presentation/accounts_screen.dart';
import 'package:orbit/shared/ledger/data/ledger_store.dart';
import 'package:orbit/shared/ledger/domain/models.dart';
import 'package:orbit/shared/ledger/domain/money.dart';

import '../../transactions/money_harness.dart';

OrbitData seed(List<Tx> txs) => OrbitData(
  groups: [],
  accounts: [],
  categories: [],
  currencies: [],
  recurring: [],
  txs: txs,
);
Tx row(String id, String account, String type, int amount) => Tx(
  id: id,
  accountId: account,
  type: type,
  amount: amount,
  date: DateTime(2026, 11, 8).millisecondsSinceEpoch,
  createdAt: 1,
  updatedAt: 1,
);

class _RefuseAccount extends LedgerGuards {
  @override
  Future<String?> accountIssue(List<Account> accounts) async => 'Account is reserved.';
}

Future<void> mode(WidgetTester t, MoneyHarness h, String name) async {
  await h.tap(t, find.byTooltip('More'));
  await t.pumpAndSettle();
  await h.tap(t, find.text(name));
  await t.pumpAndSettle();
}

void main() {
  testWidgets('Accounts totals, privacy, deleted/hidden rows and routes', (
    t,
  ) async {
    final h = MoneyHarness();
    await h.boot(
      t,
      'accounts',
      data: seed([
        row('asset', 'cash', TxType.income, 12345),
        row('debt', 'bank', TxType.expense, 2500),
      ]),
    );
    expect(find.byType(AccountsScreen), findsOneWidget);
    expect(find.text('Includes future entries'), findsNothing);
    expect(find.text('Net worth'), findsOneWidget);
    expect(find.text('₹123.45'), findsWidgets);
    expect(find.text('₹98.45'), findsWidgets);
    h.hidden.value = true;
    await t.pumpAndSettle();
    expect(find.text('₹123.45'), findsNothing);
    expect(find.text('₹98.45'), findsNothing);
    expect(find.text('••••'), findsWidgets);
    await h.tap(t, find.byKey(const ValueKey('cash')));
    await t.pumpAndSettle();
    expect(h.nav.current, 'account/cash');
    h.nav.key.currentState!.pop();
    await t.pumpAndSettle();
    await t.runAsync(() async {
      await h.store.saveAccount(cash.copyWith(hidden: true));
      await h.store.saveAccount(bank.copyWith(deleted: true));
    });
    await h.settle(t);
    expect(find.byKey(const ValueKey('cash')), findsNothing);
    expect(find.byKey(const ValueKey('bank')), findsNothing);
    await h.tap(t, find.byTooltip('Total stats'));
    await t.pumpAndSettle();
    expect(h.nav.current, 'totalstats');
    h.nav.key.currentState!.pop();
    await t.pumpAndSettle();
    await mode(t, h, AccountsScreen.aboutTotals);
    expect(find.text(AccountsScreen.totalsNote), findsOneWidget);
    await mode(t, h, 'Add');
    expect(h.nav.current, 'accountEdit/new');
    await h.close(t);
  });

  testWidgets(
    'Show/Hide and collapsed groups retain state, Back clears mode then opens txs',
    (t) async {
      final h = MoneyHarness();
      await h.boot(t, 'accounts');
      await mode(t, h, 'Show/Hide');
      await h.tap(t, find.byKey(const ValueKey('cash')));
      await h.settle(t);
      expect(h.store.state.accountById['cash']!.hidden, isTrue);
      expect(find.byKey(const ValueKey('cash')), findsOneWidget);
      await h.tap(t, find.byKey(const ValueKey('group:g')));
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('cash')), findsNothing);
      h.nav.openTab('more');
      await t.pumpAndSettle();
      h.nav.openTab('money');
      await t.pumpAndSettle();
      expect(find.text('Show/Hide'), findsOneWidget);
      expect(find.byKey(const ValueKey('cash')), findsNothing);
      await h.tap(t, find.byKey(const ValueKey('group:g')));
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('cash')), findsOneWidget);
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      expect(find.byTooltip('Total stats'), findsOneWidget);
      expect(h.nav.current, 'accounts');
      expect(find.byKey(const ValueKey('cash')), findsNothing);
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      expect(h.nav.current, 'txs');
      await h.close(t);
    },
  );

  testWidgets(
    'Delete cancel/confirm uses current account and keeps transactions',
    (t) async {
      final h = MoneyHarness();
      await h.boot(
        t,
        'accounts',
        data: seed([row('history', 'cash', TxType.income, 100)]),
      );
      await mode(t, h, 'Delete');
      await h.tap(t, find.byKey(const ValueKey('cash')));
      await t.pumpAndSettle();
      await h.tap(t, find.text('Cancel'));
      await t.pumpAndSettle();
      expect(h.store.state.accountById['cash']!.deleted, isFalse);
      await h.tap(t, find.byKey(const ValueKey('cash')));
      await t.pumpAndSettle();
      await t.runAsync(
        () => h.store.saveAccount(cash.copyWith(note: 'Changed while open')),
      );
      await h.settle(t);
      await h.tap(t, find.widgetWithText(TextButton, 'Delete'));
      await h.settle(t);
      expect(h.store.state.accountById['cash']!.deleted, isTrue);
      expect(h.store.state.accountById['cash']!.note, 'Changed while open');
      expect(h.store.state.txs.single.id, 'history');
      await h.close(t);
    },
  );

  testWidgets('Modify Orders saves atomic order and retains mode across tabs', (
    t,
  ) async {
    final h = MoneyHarness();
    await h.boot(t, 'accounts');
    await mode(t, h, 'Modify Orders');
    final cashRow = find.byKey(const ValueKey('cash'));
    await h.tap(
      t,
      find.descendant(of: cashRow, matching: find.byTooltip('Move up')),
    );
    await h.settle(t);
    expect(h.store.state.accountById['cash']!.sortOrder, 0);
    await h.tap(
      t,
      find.descendant(of: cashRow, matching: find.byTooltip('Move down')),
    );
    await h.settle(t);
    expect(
      (
        h.store.state.accountById['bank']!.sortOrder,
        h.store.state.accountById['cash']!.sortOrder,
      ),
      (0, 1),
    );
    h.nav.openTab('more');
    await t.pumpAndSettle();
    h.nav.openTab('money');
    await t.pumpAndSettle();
    expect(find.text('Modify Orders'), findsOneWidget);
    await h.tap(t, find.text('Done'));
    await t.pumpAndSettle();
    expect(
      t.getTopLeft(find.byKey(const ValueKey('bank'))).dy,
      lessThan(t.getTopLeft(cashRow).dy),
    );
    await h.close(t);
  });

  testWidgets('account guards reject destructive list actions', (t) async {
    final h = MoneyHarness();
    await h.boot(t, 'accounts', guards: _RefuseAccount());
    await mode(t, h, 'Show/Hide');
    await h.tap(t, find.byKey(const ValueKey('cash')));
    await h.settle(t);
    expect(h.store.state.accountById['cash']!.hidden, isFalse);
    await h.close(t);
  });

  testWidgets(
    'card headers and account columns mask payable and outstanding balances',
    (t) async {
      final h = MoneyHarness();
      await h.boot(
        t,
        'accounts',
        data: seed([row('charge', 'card', TxType.expense, 5000)]),
      );
      await t.runAsync(() async {
        await h.store.saveGroup(
          const AccountGroup(
            id: 'cards',
            name: 'Cards',
            kind: GroupKind.card,
            sortOrder: 1,
          ),
        );
        await h.store.saveAccount(
          const Account(
            id: 'card',
            name: 'Credit',
            groupId: 'cards',
            currency: 'INR',
            hidden: false,
            sortOrder: 0,
            statementDay: 1,
            paymentDay: 20,
          ),
        );
      });
      await h.settle(t);
      expect(find.text('Balance Payable'), findsNothing);
      expect(find.text('Outst. Balance'), findsNothing);
      // One row: the signed balance on the right, the billed or unbilled amount on the supporting line.
      expect(find.text(money(-5000, 'INR')), findsWidgets);
      final supporting = find.byKey(const ValueKey('card:supporting'));
      expect(t.widget<Text>(supporting).data, contains(money(5000, 'INR')));
      expect(t.widget<Text>(supporting).maxLines, 1);
      h.hidden.value = true;
      await t.pumpAndSettle();
      expect(find.text(money(-5000, 'INR')), findsNothing);
      expect(t.widget<Text>(supporting).data, isNot(contains(money(5000, 'INR'))));
      expect(find.text('Credit'), findsOneWidget);
      await h.close(t);
    },
  );

  double contrast(Color a, Color b) {
    final x = a.computeLuminance(), y = b.computeLuminance();
    return ((x > y ? x : y) + 0.05) / ((x > y ? y : x) + 0.05);
  }

  for (final brightness in Brightness.values) {
    testWidgets('group label is flat and uses theme text roles in ${brightness.name} theme', (t) async {
      final theme = orbitTheme(brightness: brightness);
      final scheme = theme.colorScheme;
      final h = MoneyHarness();
      await h.boot(t, 'accounts', theme: theme);
      final header = find.byKey(const ValueKey('group:g'));
      // No tinted strip: the label sits on the page (DESIGN-OVERHAUL §3.1).
      expect(find.ancestor(of: header, matching: find.byType(OrbitCard)), findsNothing);
      final label = t.widget<Text>(find.descendant(of: header, matching: find.text('Bank')));
      expect(label.style?.color, scheme.onSurfaceVariant);
      expect(label.style?.fontSize, OrbitText.label.fontSize);
      expect(label.style?.fontWeight, FontWeight.w600);
      expect(contrast(label.style!.color!, scheme.surface), greaterThanOrEqualTo(4.5));
      final total = t.widget<Text>(find.descendant(of: header, matching: find.text('₹0.00')));
      expect(total.style?.color, scheme.onSurface);
      expect(contrast(total.style!.color!, scheme.surface), greaterThanOrEqualTo(4.5));
      expect(t.getSize(header).height, greaterThanOrEqualTo(OrbitDimensions.touchTarget));
      await h.close(t);
    });
  }

  /// Text widgets drawn inside the account row keyed [id], in paint order.
  List<Text> rowTexts(WidgetTester t, String id) =>
      t.widgetList<Text>(find.descendant(of: find.byKey(ValueKey(id)), matching: find.byType(Text))).toList();

  for (final brightness in Brightness.values) {
    testWidgets('account rows use theme text and zero roles in ${brightness.name} theme', (t) async {
      final theme = orbitTheme(brightness: brightness);
      final scheme = theme.colorScheme;
      final h = MoneyHarness();
      await h.boot(t, 'accounts', theme: theme);
      for (final id in ['cash', 'bank']) {
        final texts = rowTexts(t, id);
        final name = texts.first, amount = texts.last;
        expect(name.style?.color, scheme.onSurface);
        expect(name.style?.fontSize, 14);
        expect(contrast(name.style!.color!, scheme.surface), greaterThanOrEqualTo(4.5));
        // Zero balance: plain theme text, never white on the light page.
        expect(amount.data, '₹0.00');
        expect(amount.style?.color, scheme.onSurface);
        // No leading avatar or icon on money rows.
        expect(find.descendant(of: find.byKey(ValueKey(id)), matching: find.byType(Icon)), findsNothing);
      }
      await h.close(t);
    });

    testWidgets('only negative balances are red and signed in ${brightness.name} theme', (t) async {
      final theme = orbitTheme(brightness: brightness);
      final scheme = theme.colorScheme;
      final tokens = theme.extension<OrbitTokens>()!;
      final h = MoneyHarness();
      await h.boot(
        t,
        'accounts',
        theme: theme,
        data: seed([row('asset', 'cash', TxType.income, 12345), row('debt', 'bank', TxType.expense, 2500)]),
      );
      final cashAmount = rowTexts(t, 'cash').last, bankAmount = rowTexts(t, 'bank').last;
      expect(cashAmount.data, '₹123.45');
      expect(cashAmount.style?.color, scheme.onSurface);
      expect(bankAmount.data, '−₹25.00');
      expect(bankAmount.style?.color, tokens.expense);
      for (final c in [scheme.onSurface, tokens.expense]) {
        expect(contrast(c, scheme.surface), greaterThanOrEqualTo(4.5));
      }
      final headerTotal = t.widget<Text>(
        find.descendant(of: find.byKey(const ValueKey('group:g')), matching: find.text('₹98.45')),
      );
      expect(headerTotal.style?.color, scheme.onSurface);
      // Summary card: label and lines secondary, figure primary; all ≥ 4.5:1 on the card surface.
      final card = OrbitCard.fill(scheme);
      final figure = t.widget<Text>(find.byKey(const Key('accounts-net-worth')));
      expect(figure.data, '₹98.45');
      expect(figure.style?.fontSize, OrbitText.displayFigure.fontSize);
      for (final text in [
        figure,
        t.widget<Text>(find.text('Net worth')),
        t.widget<Text>(find.text('Assets')),
        t.widget<Text>(find.text('Liabilities')),
      ]) {
        expect(contrast(text.style!.color!, card), greaterThanOrEqualTo(4.5), reason: text.data);
      }
      // Show/Hide lists hidden accounts with the dimmed name.
      await mode(t, h, 'Show/Hide');
      await h.tap(t, find.byKey(const ValueKey('cash')));
      await h.settle(t);
      final hiddenName = rowTexts(t, 'cash').first;
      expect(hiddenName.style?.color, scheme.onSurfaceVariant);
      expect(contrast(hiddenName.style!.color!, scheme.surface), greaterThanOrEqualTo(4.5));
      await h.close(t);
    });
  }

  for (final brightness in Brightness.values) {
    testWidgets('account hairlines, mode icons and Delete label use theme roles in ${brightness.name} theme', (
      t,
    ) async {
      final theme = orbitTheme(brightness: brightness);
      final scheme = theme.colorScheme;
      final h = MoneyHarness();
      await h.boot(t, 'accounts', theme: theme);
      final hairlines = t.widgetList<Divider>(find.byType(Divider)).toList();
      expect(hairlines, isNotEmpty);
      for (final d in hairlines) {
        expect(d.color, scheme.outlineVariant);
      }

      Icon icon(String id) =>
          t.widget<Icon>(find.descendant(of: find.byKey(ValueKey(id)), matching: find.byType(Icon)).first);
      await mode(t, h, 'Show/Hide');
      expect(icon('bank').color, scheme.primary);
      await h.tap(t, find.byKey(const ValueKey('cash')));
      await h.settle(t);
      expect(icon('cash').color, scheme.onSurfaceVariant);
      for (final c in [icon('bank').color!, icon('cash').color!]) {
        expect(contrast(c, scheme.surface), greaterThanOrEqualTo(3));
      }
      await h.tap(t, find.widgetWithText(TextButton, 'Done'));
      await h.settle(t);

      await mode(t, h, 'Delete');
      expect(icon('bank').color, scheme.error);
      expect(contrast(icon('bank').color!, scheme.surface), greaterThanOrEqualTo(3));
      await h.tap(t, find.byKey(const ValueKey('bank')));
      await t.pumpAndSettle();
      final delete = t.widget<Text>(find.descendant(of: find.byType(AlertDialog), matching: find.text('Delete')));
      final dialog = t.widget<Material>(
        find.descendant(of: find.byType(AlertDialog), matching: find.byType(Material)).first,
      );
      expect(delete.style?.color, scheme.error);
      expect(contrast(delete.style!.color!, dialog.color!), greaterThanOrEqualTo(4.5));
      await h.tap(t, find.widgetWithText(TextButton, 'Cancel'));
      await h.settle(t);
      expect(h.store.state.accountById['bank']!.deleted, isFalse);
      await h.close(t);
    });
  }

  for (final brightness in Brightness.values) {
    testWidgets('Accounts shows one summary card, then flat groups (${brightness.name})', (t) async {
      t.view.padding = const FakeViewPadding(top: 46);
      addTearDown(t.view.resetPadding);
      final h = MoneyHarness();
      await h.boot(t, 'accounts', theme: orbitTheme(brightness: brightness));
      expect(find.byType(OrbitCard), findsOneWidget);
      expect(find.byKey(const ValueKey('group-card:g')), findsNothing);
      final bar = t.getRect(find.byType(OrbitTopBar).first);
      final summary = t.getRect(
        find.descendant(of: find.byKey(const Key('accounts-summary')), matching: find.byType(Material)).first,
      );
      expect(summary.top - bar.bottom, moreOrLessEquals(OrbitSpacing.screenTop, epsilon: 1));
      final group = t.getRect(find.byKey(const ValueKey('group:g')));
      // 24 dp between the card and the group label's text (the label row keeps a 48 dp hit area).
      expect(group.top - summary.bottom, lessThanOrEqualTo(OrbitSpacing.sectionGap));
      expect(group.top - summary.bottom, greaterThanOrEqualTo(OrbitSpacing.s));
      for (final id in ['cash', 'bank']) {
        expect(t.getSize(find.byKey(ValueKey(id))).height, greaterThanOrEqualTo(OrbitDimensions.listRow));
        expect(t.getRect(find.byKey(ValueKey(id))).top, greaterThan(group.bottom - 1));
      }
      await h.close(t);
    });
  }

  testWidgets('long names and amounts stay on one line at 360 dp and 1.3 text scale', (t) async {
    t.view.physicalSize = const Size(360, 780);
    t.view.devicePixelRatio = 1;
    t.platformDispatcher.textScaleFactorTestValue = 1.3;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
    final h = MoneyHarness();
    await h.boot(t, 'accounts', data: seed([row('big', 'cash', TxType.income, 123456789012)]));
    await t.runAsync(() => h.store.saveAccount(cash.copyWith(name: 'Everyday household spending account')));
    await h.settle(t);
    expect(t.takeException(), isNull);
    final texts = rowTexts(t, 'cash');
    expect(texts.first.maxLines, 1);
    final amount = find.descendant(of: find.byKey(const ValueKey('cash')), matching: find.text(texts.last.data!));
    expect(t.getSize(amount).height, lessThan(30));
    expect(t.getRect(amount).right, lessThanOrEqualTo(360 - OrbitSpacing.gutter + 1));
    await h.close(t);
  });
}
