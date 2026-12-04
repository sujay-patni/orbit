import 'dart:async';

// F3 slice 3: guided setup, history, budget routes. Synthetic data only.
import 'package:flutter/material.dart' hide Flow;
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/app/route_table.dart';
import 'package:orbit/core/preferences/settings.dart';
import 'package:orbit/core/utils/dates.dart';
import 'package:orbit/features/budgets/data/budget_engine.dart';
import 'package:orbit/features/budgets/data/budget_store.dart';
import 'package:orbit/features/budgets/domain/budget_plan.dart';
import 'package:orbit/features/budgets/domain/budget_records.dart';
import 'package:orbit/features/budgets/presentation/budget_data.dart';
import 'package:orbit/features/budgets/presentation/budget_history_screen.dart';
import 'package:orbit/features/budgets/presentation/budget_routes.dart';
import 'package:orbit/features/budgets/presentation/budget_setup_screen.dart';
import 'package:orbit/features/investments/data/investment_legs.dart';
import 'package:orbit/features/shared_money/domain/personal_report.dart';
import 'package:orbit/shared/ledger/domain/ledger_view.dart';
import 'package:orbit/shared/ledger/domain/models.dart';
import 'package:orbit/shared/ledger/domain/periods.dart';

import '../../more/more_test_host.dart';

int r(int rupees) => rupees * 100;
LocalDate d(String s) => LocalDate.parse(s);
int at(String s) => d(s).startOfDayEpochMs;

const cash = Account(id: 'cash', name: 'Cash', groupId: 'g', currency: 'INR', hidden: false, sortOrder: 0);
const cashGroup = AccountGroup(id: 'g', name: 'Cash group', kind: GroupKind.cash, sortOrder: 0);
const inr = [Currency(code: 'INR', name: 'Rupee', symbol: '₹', rate: 1, main: true)];
Category cat(String id, {String? parent, bool archived = false, String type = TxType.expense}) =>
    Category(id: id, name: id, type: type, parentId: parent, sortOrder: 0, archived: archived);
final cats = [
  cat('food'),
  cat('snacks', parent: 'food'),
  cat('travel'),
  cat('old', archived: true),
  cat('salary', type: TxType.income),
];

Tx spend(String id, String day, int rupees, String? category) => Tx(
  id: id,
  type: TxType.expense,
  date: at(day),
  accountId: 'cash',
  amount: r(rupees),
  categoryId: category,
  createdAt: 1,
  updatedAt: 1,
);

LedgerView view(List<Tx> txs, List<Budget> budgets) => LedgerView(
  accounts: const [cash],
  categories: cats,
  txs: txs,
  currencies: inr,
  budgets: budgets,
  settings: const Settings(),
  loaded: true,
);

PersonalReportEntry share(String id, String day, int rupees, String? category) =>
    PersonalReportEntry(id, at(day), category, id, Flow(0, r(rupees)), id, null);

/// PLAN 2.9 example: Food Jul 7,800, Aug 9,200, Sep 8,400 → average 8,467 → suggest 8,500.
final julToSep = [
  share('a', '2026-07-10', 7800, 'food'),
  share('b', '2026-08-10', 9200, 'snacks'),
  share('c', '2026-09-10', 8400, 'food'),
  share('t', '2026-09-12', 1000, 'travel'),
];
final months = [YearMonth(2026, 7), YearMonth(2026, 8), YearMonth(2026, 9)];

BudgetEngine engine(List<Budget> budgets, {PersonalReport? personal}) => BudgetEngine(
  BudgetInputs(view: view(const [], budgets), personal: personal ?? PersonalReady(julToSep, 'INR')),
);

void main() {
  group('budgetDataFrom', () {
    final ledger = view(const [], const []);
    const personal = PersonalReady([], 'INR');
    test('loading until settings and investment legs are both read', () {
      expect(
        budgetDataFrom(
          ledger: ledger,
          personal: personal,
          legs: InvestmentLegsReady(InvestmentLegs.empty),
          records: null,
        ),
        isA<BudgetDataLoading>(),
      );
      expect(
        budgetDataFrom(
          ledger: ledger,
          personal: personal,
          legs: const InvestmentLegsLoading(),
          records: BudgetRecords.empty,
        ),
        isA<BudgetDataLoading>(),
      );
    });
    test('damaged investments or settings are unavailable, never zero', () {
      final a = budgetDataFrom(
        ledger: ledger,
        personal: personal,
        legs: const InvestmentLegsUnavailable('Investment records need review.'),
        records: BudgetRecords.empty,
      );
      expect((a as BudgetDataUnavailable).reason, 'Investment records need review.');
      expect(
        budgetDataFrom(
          ledger: ledger,
          personal: personal,
          legs: InvestmentLegsReady(InvestmentLegs.empty),
          records: BudgetRecords.empty,
          recordsError: const FormatException('bad'),
        ),
        isA<BudgetDataUnavailable>(),
      );
    });
    test('ready passes plans, marks and F8 legs through unchanged', () {
      const plan = BudgetPlan.forNewBudget('b1');
      final mark = BudgetMark('b1', d('2026-10-01'), 80);
      final data = budgetDataFrom(
        ledger: ledger,
        personal: personal,
        legs: InvestmentLegsReady(InvestmentLegs.empty),
        records: BudgetRecords(plans: {'b1': plan}, marks: {mark}),
      );
      final inputs = (data as BudgetDataReady).engine.inputs;
      expect(inputs.plans, {'b1': plan});
      expect(inputs.marks, {mark});
      expect(inputs.excludedTxIds, InvestmentLegs.empty.outOfIncomeAndSpending);
      expect(inputs.personal, same(personal));
    });
  });

  group('setupLines', () {
    test('overall then open top-level expense categories, with PLAN 2.9 numbers', () {
      final lines = setupLines(engine(const []), view(const [], const []), months);
      expect([for (final l in lines) l.categoryId], [null, 'food', 'travel']);
      final food = lines[1].suggestion;
      expect(food.perMonth, [r(7800), r(9200), r(8400)]);
      expect(food.average, 846667);
      expect(food.lowest, r(7800));
      expect(food.highest, r(9200));
      expect(food.suggested, r(8500));
      expect(lines.first.label, LedgerView.totalBudget);
      expect(lines.first.suggestion.suggested, r(9000));
    });
    test('categories that already have a budget are not offered', () {
      const taken = [
        Budget(id: 'x', categoryId: null, amount: 1, sortOrder: 0),
        Budget(id: 'y', categoryId: 'food', amount: 1, sortOrder: 1),
      ];
      final lines = setupLines(engine(taken), view(const [], taken), months);
      expect([for (final l in lines) l.categoryId], ['travel']);
    });
    test('nothing is offered while the personal report is not ready', () {
      expect(
        setupLines(engine(const [], personal: const PersonalLoading()), view(const [], const []), months),
        isEmpty,
      );
    });
  });

  test('period labels name the month or the range', () {
    expect(periodLabel(Period(d('2026-10-01'), d('2026-11-01'))), 'Oct 2026');
    expect(periodLabel(Period(d('2026-09-25'), d('2026-10-25'))), '25 Sep – 24 Oct 2026');
    expect(periodLabel(Period(d('2026-12-28'), d('2027-01-04'))), '28 Dec – 3 Jan 2027');
    expect(monthName(YearMonth(2026, 7)), 'Jul 2026');
  });

  test('routes: moved ones keep the bar, setup is a form, history has the bar', () {
    for (final name in ['budgets', 'budgetEdit/x', 'budget/x/202610', 'budgetHistory/x']) {
      expect(RouteTable.specOf(name).bar, isTrue, reason: name);
    }
    expect(RouteTable.specOf('budgetSetup').bar, isFalse);
    expect(
      budgetRoutes.keys,
      containsAll(['budgets', 'budgetEdit/{id}', 'budget/{id}/{month}', 'budgetSetup', 'budgetHistory/{id}']),
    );
  });

  testWidgets('guided setup creates budgets with their settings in one save, then history opens', (t) async {
    final host = MoreTestHost();
    final today = LocalDate.today();
    final last = BudgetEngine.lastFullMonths(today, count: 1).single;
    await host.boot(
      t,
      route: 'budgetSetup',
      withShared: true,
      accounts: const [cash],
      groups: const [cashGroup],
      categories: [cat('food')],
      txs: [spend('f1', last.atDay(10).toString(), 6000, 'food')],
    );
    await host.settle(t);
    expect(find.byKey(const Key('setup-months')), findsOneWidget);
    expect(find.byKey(const ValueKey('setup-food')), findsOneWidget);
    expect(find.text('Create 2 budgets'), findsOneWidget);
    // Untick the overall: only Food is created.
    await t.tap(find.byKey(const ValueKey('setup-overall')));
    await t.pump();
    await t.tap(find.text('Create 1 budgets'));
    await host.settle(t);
    final saved = host.store.state.budgets;
    expect(saved, hasLength(1));
    expect(saved.single.categoryId, 'food');
    expect(saved.single.amount, r(2000));
    final records = await t.runAsync(() => BudgetStore.load(host.db));
    expect(records!.plans[saved.single.id]?.basis, BudgetBasis.personalShare);
    expect(records.plans[saved.single.id]?.monthStartDay, 1);

    unawaited(host.nav.push<void>('budgetHistory/${saved.single.id}'));
    await host.settle(t);
    expect(find.textContaining('History'), findsOneWidget);
    expect(find.text(periodLabel(Period(last.atDay(1), last.plusMonths(1).atDay(1)))), findsOneWidget);
    await host.close(t);
  });
}
