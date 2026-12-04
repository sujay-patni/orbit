import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/core/design_system/charts.dart';
import 'package:orbit/core/design_system/display/money_text.dart';
import 'package:orbit/core/design_system/display/transaction_row.dart';
import 'package:orbit/core/design_system/inputs/amount/money_field.dart';
import 'package:orbit/core/preferences/settings.dart';
import 'package:orbit/core/utils/dates.dart';
import 'package:orbit/features/accounts/presentation/account_detail_screen.dart';
import 'package:orbit/shared/ledger/domain/models.dart';
import 'package:orbit/shared/ledger/domain/periods.dart';

import '../../../support/orbit_guidelines.dart';
import '../../transactions/money_harness.dart';

final now = DateTime.now();
Tx tx(
  String id,
  String type,
  int amount, {
  String account = 'cash',
  String? to,
  int? toAmount,
  int? date,
}) => Tx(
  id: id,
  type: type,
  amount: amount,
  accountId: account,
  toAccountId: to,
  toAmount: toAmount,
  date: date ?? now.millisecondsSinceEpoch,
  createdAt: 1,
  updatedAt: 1,
  note: id,
);
OrbitData seed(List<Tx> txs) => OrbitData(
  groups: [],
  accounts: [],
  categories: [],
  currencies: [],
  recurring: [],
  txs: txs,
);

void main() {
  testWidgets(
    'account periods use card cycle instead of ledger month settings',
    (t) async {
      final h = MoneyHarness();
      await h.boot(t, 'accounts', settings: const Settings(monthStartDay: 25));
      final s = h.store.state;
      final card = cash.copyWith(statementDay: 10, paymentDay: 25);
      expect(
        accountPeriod(s, cash, YearMonth(2026, 11)),
        monthPeriod(YearMonth(2026, 11), s.settings),
      );
      expect(
        accountPeriod(s, card, YearMonth(2026, 11)),
        Period(LocalDate(2026, 10, 10), LocalDate(2026, 11, 10)),
      );
      expect(
        accountMonthOf(s, card, LocalDate(2026, 11, 10)),
        YearMonth(2026, 12),
      );
      await h.close(t);
    },
  );

  testWidgets(
    'account Daily includes both transfer legs with running balance and navigation',
    (t) async {
      final h = MoneyHarness();
      await h.boot(
        t,
        'account/cash',
        previous: 'accounts',
        data: seed([
          tx(
            'income',
            TxType.income,
            10000,
            date: now.millisecondsSinceEpoch - 2,
          ),
          tx(
            'expense',
            TxType.expense,
            2000,
            date: now.millisecondsSinceEpoch - 1,
          ),
          tx(
            'incoming',
            TxType.transfer,
            1000,
            account: 'bank',
            to: 'cash',
            toAmount: 1500,
          ),
        ]),
      );
      expect(find.text('Balance today'), findsOneWidget);
      await t.scrollUntilVisible(find.text('In'), 200, scrollable: find.byType(Scrollable).first);
      expect(find.text('Out'), findsOneWidget);
      await t.scrollUntilVisible(find.text('incoming'), 200, scrollable: find.byType(Scrollable).first);
      final rows = t.widgetList<TransactionRow>(find.byType(TransactionRow)).toList();
      expect(rows.map((row) => row.title), ['incoming', 'expense', 'income']);
      expect(rows.map((row) => row.subtitle!.split(' · ').first), [
        'Balance ₹95.00',
        'Balance ₹80.00',
        'Balance ₹100.00',
      ]);
      expect(rows.first.minor, 1500);
      await h.tap(t, find.text('incoming'));
      await t.pumpAndSettle();
      expect(h.nav.current, 'edit/incoming');
      h.nav.key.currentState!.pop();
      await t.pumpAndSettle();
      await t.drag(find.byType(Scrollable).first, const Offset(0, 3000));
      await t.pumpAndSettle();
      await h.tap(t, find.text('Add entry'));
      await t.pumpAndSettle();
      expect(Uri.parse(h.nav.current).queryParameters['preset'], 'acct:cash');
      await h.close(t);
    },
  );

  testWidgets(
    'Monthly/year selection and chart state survive tab return; Back resets instance',
    (t) async {
      final h = MoneyHarness();
      await h.boot(t, 'account/cash', previous: 'accounts');
      await t.scrollUntilVisible(find.text('Monthly'), 150, scrollable: find.byType(Scrollable).first);
      await h.tap(t, find.text('Monthly'));
      await t.pumpAndSettle();
      await h.tap(t, find.bySemanticsLabel('Previous'));
      await t.pumpAndSettle();
      final year = now.year - 1;
      expect(find.text('$year'), findsOneWidget);
      await t.ensureVisible(find.text('Six-month trend'));
      await t.pumpAndSettle();
      await h.tap(t, find.text('Six-month trend'));
      await t.pumpAndSettle();
      await t.scrollUntilVisible(
        find.byWidgetPredicate((widget) => widget is LineChart && widget.showValues),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.byWidgetPredicate((widget) => widget is LineChart && widget.showValues), findsOneWidget);
      h.nav.openTab('more');
      await t.pumpAndSettle();
      h.nav.openTab('money');
      await t.pumpAndSettle();
      expect(find.byType(AccountDetailScreen), findsOneWidget);
      await t.drag(find.byType(Scrollable).first, const Offset(0, 3000));
      await t.pumpAndSettle();
      await t.scrollUntilVisible(find.text('$year'), 150, scrollable: find.byType(Scrollable).first);
      expect(find.text('$year'), findsOneWidget);
      await t.scrollUntilVisible(
        find.byWidgetPredicate((widget) => widget is LineChart && widget.showValues),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.byWidgetPredicate((widget) => widget is LineChart && widget.showValues), findsOneWidget);
      await t.drag(find.byType(Scrollable).first, const Offset(0, 3000));
      await t.pumpAndSettle();
      await h.tap(t, find.text('Six-month trend'));
      await t.pumpAndSettle();
      await t.scrollUntilVisible(
        find.byKey(const ValueKey('period:Dec')),
        150,
        scrollable: find.byType(Scrollable).first,
      );
      // Compact rows (F1 §15) can stop the scroll with the chip under the bottom bar; bring it fully in view.
      await t.ensureVisible(find.byKey(const ValueKey('period:Dec')));
      await t.pumpAndSettle();
      await h.tap(t, find.byKey(const ValueKey('period:Dec')));
      await t.pumpAndSettle();
      expect(find.text('Dec $year'), findsOneWidget);
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      unawaited(h.nav.push<void>('account/cash'));
      await t.pumpAndSettle();
      expect(find.byWidgetPredicate((widget) => widget is LineChart && widget.showValues), findsNothing);
      await t.scrollUntilVisible(find.text('Nothing in this period.'), 200, scrollable: find.byType(Scrollable).first);
      expect(find.text('Nothing in this period.'), findsOneWidget);
      await h.close(t);
    },
  );

  testWidgets('missing account is explicit and card Pay uses shared preset', (
    t,
  ) async {
    final h = MoneyHarness();
    await h.boot(t, 'account/missing');
    expect(find.text('Account not found.'), findsOneWidget);
    await t.binding.handlePopRoute();
    await t.pumpAndSettle();
    await t.runAsync(
      () => h.store.saveAccount(cash.copyWith(statementDay: 1, paymentDay: 20)),
    );
    await h.settle(t);
    unawaited(h.nav.push<void>('account/cash'));
    await t.pumpAndSettle();
    expect(find.text('Outstanding'), findsOneWidget);
    await t.scrollUntilVisible(find.text('Statement'), 150, scrollable: find.byType(Scrollable).first);
    expect(find.text('Statement'), findsOneWidget);
    await t.drag(find.byType(Scrollable).first, const Offset(0, 3000));
    await t.pumpAndSettle();
    await h.tap(t, find.text('Pay'));
    await t.pumpAndSettle();
    expect(Uri.parse(h.nav.current).queryParameters['preset'], 'pay:cash');
    await h.close(t);
  });

  testWidgets('Set balance previews the complete ledger adjustment, including saved future entries', (t) async {
    t.view.physicalSize = const Size(360, 780);
    t.view.devicePixelRatio = 1;
    t.platformDispatcher.textScaleFactorTestValue = 1.3;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
    final h = MoneyHarness();
    await h.boot(
      t,
      'account/cash',
      data: seed([
        tx('today', TxType.income, 10000),
        tx('future', TxType.income, 2000, date: now.add(const Duration(days: 2)).millisecondsSinceEpoch),
      ]),
    );
    expect(find.text('Balance today'), findsOneWidget);
    expect(t.widgetList<MoneyText>(find.byType(MoneyText)).first.minor, 10000);
    await t.scrollUntilVisible(find.text('Set balance'), 150, scrollable: find.byType(Scrollable).first);
    await h.tap(t, find.text('Set balance'));
    await t.pumpAndSettle();
    final sheet = find.byType(BottomSheet);
    expect(find.text('Includes future-dated entries'), findsOneWidget);
    final semantics = t.ensureSemantics();
    try {
      await expectMeetsOrbitGuidelines(t);
    } finally {
      semantics.dispose();
    }
    final amount = find.descendant(of: find.byType(MoneyField), matching: find.byType(TextField));
    await t.enterText(amount, '130');
    await t.pumpAndSettle();
    final figures = t.widgetList<MoneyText>(find.descendant(of: sheet, matching: find.byType(MoneyText)));
    expect(figures.map((figure) => figure.minor), [12000, 1000]);
    await h.tap(t, find.descendant(of: sheet, matching: find.widgetWithText(FilledButton, 'Set balance')));
    await h.settle(t);
    expect(h.store.state.txs.where((entry) => !{'today', 'future'}.contains(entry.id)).single.amount, 1000);
    await h.close(t);
  });

  testWidgets(
    'Total Stats uses historical included balances, period state and private charts',
    (t) async {
      final h = MoneyHarness();
      await h.boot(
        t,
        'totalstats',
        previous: 'accounts',
        data: seed([
          tx('cash', TxType.income, 5000),
          tx('excluded', TxType.income, 99999, account: 'bank'),
          tx(
            'future',
            TxType.income,
            7000,
            date: DateTime(now.year, now.month + 2).millisecondsSinceEpoch,
          ),
        ]),
      );
      await t.runAsync(
        () => h.store.saveAccount(bank.copyWith(includeInTotals: false)),
      );
      await h.settle(t);
      expect(t.widget<LineChart>(find.byType(LineChart)).points.last.$2, 5000);
      await h.tap(t, find.bySemanticsLabel('Previous'));
      await t.pumpAndSettle();
      expect(t.widget<LineChart>(find.byType(LineChart)).points.last.$2, 0);
      final points = t.widget<LineChart>(find.byType(LineChart)).points;
      h.nav.openTab('more');
      await t.pumpAndSettle();
      h.nav.openTab('money');
      await t.pumpAndSettle();
      expect(t.widget<LineChart>(find.byType(LineChart)).points, points);
      h.hidden.value = true;
      await t.pumpAndSettle();
      expect(find.text('Amounts hidden'), findsWidgets);
      expect(find.text('••••'), findsOneWidget);
      await h.close(t);
    },
  );
}
