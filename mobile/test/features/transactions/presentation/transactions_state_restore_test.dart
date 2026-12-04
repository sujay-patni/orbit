import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/core/utils/dates.dart';
import 'package:orbit/features/transactions/presentation/transaction_lists.dart';
import 'package:orbit/features/transactions/presentation/transaction_monthly.dart';
import 'package:orbit/shared/ledger/data/ledger_store.dart';
import 'package:orbit/shared/ledger/domain/models.dart';
import 'package:orbit/shared/ledger/domain/periods.dart';

import '../money_harness.dart';

void main() {
  testWidgets(
    'Transactions preserves list scroll between its Daily and Note views',
    (t) async {
      final h = MoneyHarness();
      final now = DateTime.now();
      await h.boot(
        t,
        'txs',
        data: OrbitData(
          groups: [],
          accounts: [],
          categories: [],
          currencies: [],
          recurring: [],
          txs: [
            for (var i = 0; i < 60; i++)
              Tx(
                id: 'row$i',
                type: TxType.expense,
                date: now.millisecondsSinceEpoch - i * 1000,
                accountId: 'cash',
                categoryId: 'food',
                amount: 100,
                note: 'Synthetic row $i',
                createdAt: 1,
                updatedAt: 1,
              ),
          ],
        ),
      );
      Finder scroll() => find.descendant(
        of: find.byType(DailyTransactionList),
        matching: find.byType(Scrollable),
      );
      await t.drag(scroll(), const Offset(0, -700));
      await t.pumpAndSettle();
      final before = t.state<ScrollableState>(scroll()).position.pixels;
      expect(before, greaterThan(0));
      await h.tap(t, find.text('Note'));
      await t.pumpAndSettle();
      await h.tap(t, find.text('Daily'));
      await t.pumpAndSettle();
      expect(t.state<ScrollableState>(scroll()).position.pixels, before);
      h.nav.openTab('more');
      await t.pumpAndSettle();
      h.nav.openTab('money');
      await t.pumpAndSettle();
      expect(t.state<ScrollableState>(scroll()).position.pixels, before);
      await h.close(t);
    },
  );

  testWidgets('Money tab restores the Transactions subview and period', (
    t,
  ) async {
    final h = MoneyHarness();
    await h.boot(t, 'txs');
    await h.tap(t, find.text('Monthly'));
    await t.pumpAndSettle();
    await h.tap(t, find.bySemanticsLabel('Previous'));
    await t.pumpAndSettle();
    final year = t.widget<MonthlyTransactionList>(find.byType(MonthlyTransactionList)).year;
    final month = '$year-12';
    final row = find.byKey(ValueKey('month:$month'));
    await h.tap(t, row);
    await t.pumpAndSettle();
    expect(t.widget<PeriodSummaryRow>(row).expanded, isTrue);
    h.nav.openTab('more');
    await t.pumpAndSettle();
    h.nav.openTab('money');
    await t.pumpAndSettle();
    expect(find.byType(MonthlyTransactionList), findsOneWidget);
    expect(
      t.widget<MonthlyTransactionList>(find.byType(MonthlyTransactionList)).year,
      year,
    );
    expect(t.widget<PeriodSummaryRow>(row).expanded, isTrue);
    h.nav.openMoney('accounts');
    await t.pumpAndSettle();
    h.nav.openMoney('txs');
    await t.pumpAndSettle();
    expect(t.widget<PeriodSummaryRow>(row).expanded, isTrue);
    await h.tap(t, row);
    await t.pumpAndSettle();
    await h.tap(t, find.text('Daily'));
    await t.pumpAndSettle();
    await h.tap(t, find.text('Monthly'));
    await t.pumpAndSettle();
    expect(t.widget<PeriodSummaryRow>(row).expanded, isFalse);
    await h.close(t);
  });

  testWidgets('normal Back discards Transactions period and subview', (
    t,
  ) async {
    final h = MoneyHarness();
    await h.boot(t, 'txs');
    await h.tap(t, find.text('Monthly'));
    await t.pumpAndSettle();
    await h.tap(t, find.bySemanticsLabel('Previous'));
    await t.pumpAndSettle();
    await t.binding.handlePopRoute();
    await t.pumpAndSettle();
    expect(h.nav.current, 'home');
    h.nav.openTab('money');
    await t.pumpAndSettle();
    expect(find.byType(DailyTransactionList), findsOneWidget);
    expect(find.byType(MonthlyTransactionList), findsNothing);
    final month = monthOf(LocalDate.today(), h.store.state.settings);
    expect(
      find.text('${transactionMonthLabels[month.month - 1]} ${month.year}'),
      findsOneWidget,
    );
    await h.close(t);
  });

  testWidgets('filter-forced Daily is saved and selection stays transient', (
    t,
  ) async {
    final h = MoneyHarness();
    await h.boot(
      t,
      'txs',
      data: OrbitData(
        groups: [],
        accounts: [],
        categories: [],
        currencies: [],
        recurring: [],
        txs: [
          Tx(
            id: 'row',
            type: TxType.expense,
            date: DateTime.now().millisecondsSinceEpoch,
            accountId: 'cash',
            categoryId: 'food',
            amount: 100,
            note: 'Pick me',
            createdAt: 1,
            updatedAt: 1,
          ),
        ],
      ),
    );
    await h.tap(t, find.text('Note'));
    await t.pumpAndSettle();
    h.store.filter.value = const TxFilter(accounts: {'cash'});
    await t.pumpAndSettle();
    expect(find.byType(DailyTransactionList), findsOneWidget);
    await t.longPress(find.text('Pick me'));
    await t.pumpAndSettle();
    expect(h.store.transactionSelection.value, isTrue);
    h.nav.openTab('more');
    await t.pumpAndSettle();
    expect(h.store.transactionSelection.value, isFalse);
    h.nav.openTab('money');
    await t.pumpAndSettle();
    expect(h.store.transactionSelection.value, isFalse);
    expect(find.byTooltip('Delete selected'), findsNothing);
    expect(find.byType(DailyTransactionList), findsOneWidget);
    expect(h.store.filter.value.accounts, {'cash'});
    await h.close(t);
  });
}
