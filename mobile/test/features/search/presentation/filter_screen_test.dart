import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/core/routing/navigation.dart';
import 'package:orbit/core/utils/dates.dart';
import 'package:orbit/features/search/data/saved_search_repository.dart';
import 'package:orbit/features/search/presentation/filter_screen.dart';
import 'package:orbit/shared/ledger/data/ledger_store.dart';
import 'package:orbit/shared/ledger/domain/models.dart';

import '../../transactions/money_harness.dart';

final now = DateTime.now();
final month = YearMonth(now.year, now.month);
Tx tx(
  String id,
  int amount, {
  String type = TxType.expense,
  String account = 'cash',
  String? to,
}) => Tx(
  id: id,
  type: type,
  date: DateTime(now.year, now.month, now.day, 13, 45).millisecondsSinceEpoch,
  accountId: account,
  toAccountId: to,
  categoryId: type == TxType.expense ? 'food' : null,
  amount: amount,
  note: id,
  createdAt: 1,
  updatedAt: 1,
);
OrbitData seed() => OrbitData(
  groups: [],
  accounts: [],
  categories: [],
  currencies: [],
  recurring: [],
  txs: [
    tx('Coffee', 450),
    tx('Shop', 300, account: 'bank'),
    tx('Salary', 900000, type: TxType.income),
    tx('Move', 1000, type: TxType.transfer, to: 'bank'),
  ],
);

Future<void> tapText(WidgetTester t, MoneyHarness h, String text) async {
  await h.tap(t, find.text(text).last);
  await h.settle(t);
}

OrbitRouteUiState bucket(WidgetTester t) => OrbitRouteUiState.of(t.element(find.byType(FilterScreen)));

void main() {
  testWidgets(
    'Account tab selects accounts; rings show the selected month share',
    (t) async {
      final h = MoneyHarness();
      await h.boot(t, 'filter/$month', previous: 'txs', data: seed());
      expect(
        find.text('Preview entries in any selected account or category for this month.'),
        findsOneWidget,
      );
      Finder cell(String row, String value) => find.descendant(
        of: find.ancestor(of: find.text(row), matching: find.byType(InkWell)).first,
        matching: find.text(value),
      );
      expect(cell('All', 'Transfer-In'), findsOneWidget);
      expect(cell('Cash', '₹9,000.00'), findsOneWidget, reason: 'Cash income');
      expect(cell('Cash', '₹4.50'), findsOneWidget, reason: 'Cash expense');
      expect(cell('Cash', '₹10.00'), findsOneWidget, reason: 'Cash transfer out');
      expect(cell('Bank', '₹10.00'), findsOneWidget, reason: 'Bank transfer in');
      expect(find.text('0%'), findsNWidgets(2));
      await tapText(t, h, 'Cash');
      expect(h.store.filter.value.accounts, {'cash'});
      expect(find.text('1 account · 0 categories'), findsOneWidget);
      expect(find.text('100%'), findsOneWidget, reason: 'all income on Cash');
      expect(find.text('60%'), findsOneWidget, reason: '450 of 750 expense');
      await tapText(t, h, 'Clear selection');
      expect(h.store.filter.value.active, isFalse);
      await tapText(t, h, 'All');
      expect(h.store.filter.value.accounts, {'cash', 'bank'});
      await tapText(t, h, 'All');
      expect(h.store.filter.value.accounts, isEmpty);
      await h.tap(t, find.bySemanticsLabel('Close filter'));
      await h.settle(t);
      expect(h.nav.current, 'txs');
      expect(h.store.state.txs, hasLength(4), reason: 'selection only');
      await h.close(t);
    },
  );

  testWidgets('category tabs list top categories, Modified Bal. and All', (
    t,
  ) async {
    final h = MoneyHarness();
    await h.boot(t, 'filter/$month', previous: 'txs', data: seed());
    await tapText(t, h, 'EXPENSES');
    expect(find.text('Food'), findsOneWidget);
    expect(find.text('₹7.50'), findsWidgets);
    expect(find.text('Modified Bal.'), findsOneWidget);
    await tapText(t, h, 'Food');
    expect(h.store.filter.value.categories, {'food'});
    expect(find.text('100%'), findsOneWidget);
    await tapText(t, h, 'All');
    expect(h.store.filter.value.categories, {'food', 'none:expense'});
    await tapText(t, h, 'INCOME');
    await tapText(t, h, 'All');
    expect(h.store.filter.value.categories, {
      'food',
      'none:expense',
      'none:income',
    });
    expect(find.text('0 accounts · 3 categories'), findsOneWidget);
    await h.close(t);
  });

  testWidgets('preview month and tab survive tab return; Back resets', (
    t,
  ) async {
    final h = MoneyHarness();
    await h.boot(t, 'filter/$month', previous: 'txs', data: seed());
    await tapText(t, h, 'EXPENSES');
    await h.tap(t, find.bySemanticsLabel('Previous'));
    await h.settle(t);
    expect(find.text('₹7.50'), findsNothing, reason: 'previous month empty');
    h.nav.openTab('more');
    await t.pumpAndSettle();
    h.nav.openTab('money');
    await h.settle(t);
    expect(bucket(t).read<String>('filter.month'), '${month.plusMonths(-1)}');
    expect(bucket(t).read<int>('filter.tab'), 1);
    expect(find.text('Food'), findsOneWidget);
    await t.binding.handlePopRoute();
    await h.settle(t);
    unawaited(h.nav.push<void>('filter/$month'));
    await h.settle(t);
    expect(bucket(t).read<String>('filter.month'), '$month');
    expect(bucket(t).read<int>('filter.tab'), 2);
    await h.close(t);
  });

  testWidgets('saved selection loads into Search as accounts-OR-categories', (
    t,
  ) async {
    final h = MoneyHarness();
    await h.boot(t, 'filter/$month', previous: 'txs', data: seed());
    h.store.filter.value = const TxFilter(accounts: {'bank'});
    await h.settle(t);
    await tapText(t, h, 'Save search');
    await t.enterText(
      find.byWidgetPredicate(
        (w) => w is TextField && w.decoration?.labelText == 'Name',
      ),
      'Bank only',
    );
    await t.pump();
    await tapText(t, h, 'Save');
    final rows = await t.runAsync(
      () => SavedSearchRepository.of(h.runtime).all(),
    );
    expect(rows!.single.name, 'Bank only');
    await tapText(t, h, 'Saved searches');
    await tapText(t, h, 'Load');
    expect(h.nav.current, startsWith('search?q='));
    expect(find.text('Account: Bank · Remove'), findsOneWidget);
    expect(
      find.text('Accounts OR categories; other criteria must all match'),
      findsOneWidget,
    );
    await h.close(t);
  });

  testWidgets('hidden amounts mask lines, totals and rings', (t) async {
    final h = MoneyHarness();
    h.hidden.value = true;
    await h.boot(t, 'filter/$month', previous: 'txs', data: seed());
    expect(find.text('Amounts hidden'), findsNWidgets(2));
    expect(find.textContaining('₹'), findsNothing);
    await h.close(t);
  });

  testWidgets('filter fits 360dp at 3x text on every tab', (t) async {
    t.view.physicalSize = const Size(360, 640);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    final h = MoneyHarness();
    await h.boot(
      t,
      'filter/$month',
      previous: 'txs',
      data: seed(),
      textScale: 3,
    );
    h.store.filter.value = const TxFilter(accounts: {'cash'});
    await h.settle(t);
    final list = find.byType(ListView).first;
    const tabs = ['INCOME', 'EXPENSES', 'ACCOUNT'];
    for (final tab in ['EXPENSES', 'INCOME', 'ACCOUNT']) {
      await t.drag(list, const Offset(0, 3000));
      await h.settle(t);
      await t.dragUntilVisible(find.text(tab), list, const Offset(0, -100));
      await h.settle(t);
      await t.tap(find.text(tab));
      await h.settle(t);
      expect(bucket(t).read<int>('filter.tab'), tabs.indexOf(tab));
      await t.drag(list, const Offset(0, -3000));
      await h.settle(t);
    }
    expect(t.takeException(), isNull);
    await h.close(t);
  });
}
