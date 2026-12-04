import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/core/database/orbit_database.dart' show BudgetRecordRow;
import 'package:orbit/core/design_system/page_frame.dart';
import 'package:orbit/core/utils/dates.dart';
import 'package:orbit/features/budgets/domain/budget_plan.dart';
import 'package:orbit/features/budgets/domain/budget_records.dart';
import 'package:orbit/features/budgets/presentation/budget_screens.dart';
import 'package:orbit/features/budgets/presentation/budget_setup_screen.dart';
import 'package:orbit/features/budgets/presentation/budgets_home_card.dart';
import 'package:orbit/features/home/presentation/home_card.dart';
import 'package:orbit/features/home/presentation/home_card_observation.dart';
import 'package:orbit/features/home/presentation/home_card_view.dart';
import 'package:orbit/features/home/presentation/home_catalogue.dart';
import 'package:orbit/features/transactions/presentation/transaction_total.dart';
import 'package:orbit/shared/ledger/presentation/ledger_scope.dart';

import '../../more/more_test_host.dart';
import 'budget_monthly_consistency_test.dart' as fx;

void main() {
  testWidgets(
    'Total keeps weekly periods separate and drills into the exact canonical week',
    (t) async {
      final h = MoreTestHost();
      await h.boot(
        t,
        route: 'budget-total',
        withShared: true,
        accounts: [fx.cash],
        groups: [fx.group],
        categories: [fx.food],
        txs: [fx.expense('Counted', '2026-11-10', 12000)],
        budgets: [fx.budget.copyWith(amount: 10000)],
        seed: () => h.db
            .into(h.db.budgetRecords)
            .insert(
              BudgetRecordRow(
                recordKey: 'plan:b',
                json: BudgetRecordCodec.planJson(
                  const BudgetPlan.legacy('b').copyWith(kind: BudgetPeriodKind.weekly),
                ),
              ),
            ),
        testRoutes: {
          'budget-total': (c, _) => PageFrame(
            route: 'budget-total',
            child: SingleChildScrollView(
              child: TransactionBudgetRows(
                s: LedgerScope.of(c).state,
                month: YearMonth(2026, 11),
                onOpen: (_) => fail('Exact route must bypass the old month callback'),
              ),
            ),
          ),
        },
      );
      await h.settle(t);
      final row = find.byKey(const ValueKey('budget:b:20261109'));
      await t.scrollUntilVisible(
        row,
        150,
        scrollable: find.byType(Scrollable).first,
      );
      expect(
        find.descendant(of: row, matching: find.text('(₹120.00)')),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: row,
          matching: find.textContaining('Weekly · Ledger'),
        ),
        findsOneWidget,
      );
      await t.tap(row);
      await h.settle(t);
      expect(h.nav.current, 'budget/b/20261109');
      expect(find.byType(BudgetDetailScreen), findsOneWidget);
      await h.close(t);
    },
  );
  for (final hidden in [false, true]) {
    testWidgets(
      'Home retains known spending, masks typed pair and uses setup override (hidden=$hidden)',
      (t) async {
        final h = MoreTestHost();
        late BudgetsCardModel model;
        late HomeCardSource source;
        await h.boot(
          t,
          route: 'budget-card',
          hidden: hidden,
          accounts: [fx.cash],
          groups: [fx.group],
          categories: [fx.food],
          txs: [fx.expense('Known', '2026-11-10', 12000)],
          testRoutes: {
            'budget-card': (c, _) => PageFrame(
              route: 'budget-card',
              child: HomeSourceCard(
                card: HomeCatalogueCard.of(source, slot: 10),
                observation: HomeCardObservation.of(h.runtime, source),
              ),
            ),
          },
          seed: () async {
            model = BudgetsCardModel(
              h.runtime,
              now: () => DateTime(2026, 11, 10),
            );
            source = HomeCardSource(
              id: 'budgets',
              title: 'Spending & budgets',
              open: const PushRoute('budgets'),
              watch: (_) => model.state,
            );
          },
        );
        await h.settle(t);
        expect(find.text('My spending this month'), findsOneWidget);
        expect(find.text('No budget yet'), findsOneWidget);
        expect(find.text(hidden ? '••••' : '₹120.00'), findsWidgets);
        await t.tap(find.text('Spending & budgets'));
        await h.settle(t);
        expect(h.nav.current, 'budgetSetup');
        expect(find.byType(BudgetSetupScreen), findsOneWidget);
        await h.close(t);
        await t.runAsync(model.dispose);
      },
    );
  }
  testWidgets(
    'configured Home card renders both typed values and hides all amounts',
    (t) async {
      final h = MoreTestHost();
      late BudgetsCardModel model;
      late HomeCardSource source;
      await h.boot(
        t,
        route: 'budget-card',
        hidden: true,
        accounts: [fx.cash],
        groups: [fx.group],
        categories: [fx.food],
        txs: [fx.expense('Known', '2026-11-10', 12000)],
        budgets: [fx.budget.copyWith(amount: 10000)],
        testRoutes: {
          'budget-card': (c, _) => PageFrame(
            route: 'budget-card',
            child: HomeSourceCard(
              card: HomeCatalogueCard.of(source, slot: 10),
              observation: HomeCardObservation.of(h.runtime, source),
            ),
          ),
        },
        seed: () async {
          model = BudgetsCardModel(
            h.runtime,
            now: () => DateTime(2026, 11, 10),
          );
          source = HomeCardSource(
            id: 'budgets',
            title: 'Spending & budgets',
            open: const PushRoute('budgets'),
            watch: (_) => model.state,
          );
        },
      );
      await h.settle(t);
      expect(find.textContaining('•••• of ••••'), findsOneWidget);
      expect(find.textContaining('₹'), findsNothing);
      await h.close(t);
      await t.runAsync(model.dispose);
    },
  );
}
