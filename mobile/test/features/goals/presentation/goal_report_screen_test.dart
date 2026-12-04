import 'dart:async';

// F6 wave28 (R1 ruling 33): the small read-only per-goal report. Figures come from GoalSummaries only.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/app/route_table.dart';
import 'package:orbit/core/utils/dates.dart';
import 'package:orbit/features/goals/domain/goal.dart';
import 'package:orbit/features/goals/domain/goal_link_engine.dart';
import 'package:orbit/features/goals/domain/goal_summary.dart';
import 'package:orbit/features/goals/presentation/goals_routes.dart';
import 'package:orbit/shared/ledger/domain/models.dart';

import '../../more/more_test_host.dart';
import 'goal_form_actions.dart';

// Synthetic data only.
const bankGroup = AccountGroup(
  id: 'g',
  name: 'Bank',
  kind: GroupKind.cash,
  sortOrder: 0,
);
const hdfc = Account(
  id: 'hdfc',
  name: 'HDFC',
  groupId: 'g',
  currency: 'INR',
  hidden: false,
  sortOrder: 0,
);
final _today = DateTime.now();
Tx _tx(String id, String type, int amount, String note) => Tx(
  id: id,
  type: type,
  date: DateTime(
    _today.year,
    _today.month,
    _today.day,
    12,
  ).millisecondsSinceEpoch,
  accountId: 'hdfc',
  amount: amount,
  note: note,
  createdAt: 1,
  updatedAt: 1,
);

void main() {
  late MoreTestHost host;
  setUp(() => host = MoreTestHost());

  Future<void> boot(WidgetTester t, {bool hidden = false}) async {
    await host.boot(
      t,
      route: 'goals',
      withGoals: true,
      hidden: hidden,
      accounts: [hdfc],
      groups: [bankGroup],
      testRoutes: goalsRoutes,
      txs: [
        _tx('salary', TxType.income, 5000000, 'Salary'),
        _tx('flight', TxType.expense, 1200000, 'Flight'),
      ],
    );
    await host.settle(t);
    final repo = host.goalsRepository!;
    await t.runAsync(() async {
      await repo.save(
        const Goal(
          id: 'goa',
          name: 'Goa',
          kind: Goal.saving,
          currency: 'INR',
          targetMinor: 6000000,
          dueDate: null,
          nextContributionDate: '2030-01-31',
          createdAt: 1,
          updatedAt: 1,
        ),
        expectedGeneration: repo.generationToken,
        expectedRevision: null,
      );
      await repo.allocate('goa', 0, {'hdfc': 3000000}, repo.generationToken);
      await repo.link(
        'goa',
        1,
        'flight',
        const LinkPlan(
          role: GoalLink.purchase,
          amount: 1200000,
          sources: {'hdfc': 1200000},
        ),
        repo.generationToken,
      );
    });
    await host.settle(t);
  }

  Future<void> open(WidgetTester t) async {
    unawaited(host.nav.push<void>('goal/goa'));
    await host.settle(t);
    await tapGoalControl(t, 'Report');
    await host.settle(t);
    expect(host.nav.current, 'goal/goa/report');
  }

  testWidgets(
    'shows the current GoalSummary fields and this month from GoalSummaries.period, read-only',
    (t) async {
      await boot(t);
      final before = host.goalsRepository!.state.value;
      await open(t);
      final s = host.goalsRepository!.state.value;
      final asOf = LocalDate.fromDateTime(host.goalsRepository!.clock());
      final now = (GoalSummaries.current(
        s,
        asOf,
      ) as GoalsReady<GoalsOverview>).value.goals.single;
      final period = (GoalSummaries.period(
        s,
        LocalDate(asOf.year, asOf.month, 1),
        asOf,
        asOf: asOf,
      ) as GoalsReady<GoalPeriodOverview>).value.goals.single.totals;
      // The values shown are exactly the read model's fields.
      expect(
        (now.progress.target, now.progress.reserved, now.progress.spent),
        (6000000, 1800000, 1200000),
      );
      expect((period.contributed, period.used), (3000000, 1200000));
      expect(find.text('Goa report'), findsOneWidget);
      expect(find.text('Target: ₹60,000.00'), findsOneWidget);
      expect(find.text('Reserved: ₹18,000.00'), findsOneWidget);
      expect(
        find.text('Spent: ₹12,000.00'),
        findsNWidgets(2),
      ); // now and this month
      expect(find.text('Still to set aside: ₹30,000.00'), findsOneWidget);
      expect(find.text('Set aside: ₹30,000.00'), findsOneWidget);
      expect(find.text('Released: ₹0.00'), findsOneWidget);
      expect(
        find.textContaining('Flight · Purchase · ₹12,000.00'),
        findsOneWidget,
      );
      final basis = find.textContaining('Current retained links by entry date');
      await t.scrollUntilVisible(basis, 200);
      expect(basis, findsOneWidget);
      // Read-only: no write controls, nothing changed.
      for (final label in ['Link', 'Unlink', 'Release', 'Add a purchase']) {
        expect(
          find.widgetWithText(TextButton, label),
          findsNothing,
          reason: label,
        );
      }
      expect(host.goalsRepository!.state.value.goals, before.goals);
      expect(host.goalsRepository!.state.value.links, before.links);
      await host.close(t);
    },
  );

  testWidgets('range chips re-read the period; the choice survives a rebuild', (
    t,
  ) async {
    await boot(t);
    await open(t);
    await t.tap(find.text('This year'));
    await host.settle(t);
    final asOf = LocalDate.fromDateTime(host.goalsRepository!.clock());
    expect(find.text('${LocalDate(asOf.year, 1, 1)} to $asOf'), findsOneWidget);
    expect(
      t.widget<ChoiceChip>(find.widgetWithText(ChoiceChip, 'This year')).selected,
      isTrue,
    );
    await host.close(t);
  });

  testWidgets('hidden amounts: every figure is masked', (t) async {
    await boot(t, hidden: true);
    await open(t);
    expect(find.text('Target: ••••'), findsOneWidget);
    expect(find.text('Set aside: ••••'), findsOneWidget);
    expect(find.textContaining('Flight · Purchase · ••••'), findsOneWidget);
    expect(find.textContaining('₹'), findsNothing);
    await host.close(t);
  });

  testWidgets('an unknown goal says so instead of showing figures', (t) async {
    await boot(t);
    unawaited(host.nav.push<void>('goal/missing/report'));
    await host.settle(t);
    expect(
      find.text('This goal is no longer available. Go back and reopen Goals.'),
      findsOneWidget,
    );
    expect(find.textContaining('₹'), findsNothing);
    await host.close(t);
  });

  test('route registered without a bar, tab More', () {
    final spec = RouteTable.specOf('goal/x/report');
    expect((spec.bar, spec.tab), (false, 'more'));
  });
}
