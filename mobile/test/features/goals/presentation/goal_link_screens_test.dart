import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/app/route_table.dart';
import 'package:orbit/features/goals/domain/goal.dart';
import 'package:orbit/features/goals/domain/goal_link_engine.dart';
import 'package:orbit/features/goals/presentation/goal_editor_action.dart';
import 'package:orbit/features/goals/presentation/goals_routes.dart';
import 'package:orbit/shared/ledger/domain/models.dart';

import '../../more/more_test_host.dart';
import 'goal_form_actions.dart';

// Synthetic data only.
const bank = Account(id: 'hdfc', name: 'HDFC', groupId: 'g', currency: 'INR', hidden: false, sortOrder: 0);
const group = AccountGroup(id: 'g', name: 'Bank', kind: GroupKind.cash, sortOrder: 0);
Tx _tx(String id, String type, int amount, String note) => Tx(
  id: id,
  type: type,
  date: 86400000 * 100,
  accountId: 'hdfc',
  amount: amount,
  note: note,
  createdAt: 1,
  updatedAt: 1,
);

void main() {
  late MoreTestHost host;
  setUp(() => host = MoreTestHost());

  Future<void> boot(WidgetTester t) async {
    await host.boot(
      t,
      route: 'goals',
      withGoals: true,
      accounts: [bank],
      groups: [group],
      testRoutes: goalsRoutes,
      txs: [_tx('salary', TxType.income, 5000000, 'Salary'), _tx('flight', TxType.expense, 1200000, 'Flight')],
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
    });
    await host.settle(t);
  }

  Future<void> tap(WidgetTester t, String label) async {
    await tapGoalControl(t, label);
    await host.settle(t);
  }

  testWidgets('Link to goal from an entry: pick goal, default release from the same account, figures update', (
    t,
  ) async {
    await boot(t);
    unawaited(host.nav.push<void>('goalLink?tx=flight'));
    await host.settle(t);
    expect(find.text('Money'), findsNothing); // no bottom bar
    expect(find.text('Choose the goal this entry was for.'), findsOneWidget);
    await tap(t, 'Goa');
    expect(t.widget<TextField>(find.byType(TextField)).controller!.text, '12000');
    expect(find.textContaining('reserved in HDFC'), findsOneWidget);
    await tap(t, 'Link');
    expect(host.nav.current, 'goals');
    final s = host.goalsRepository!.state.value;
    final p = GoalLinkEngine.progress(s, s.goals.single);
    expect((p.reserved, p.spent, p.funded), (1800000, 1200000, 3000000));
    expect(await t.runAsync(() => host.db.select(host.db.txs).get()), hasLength(2)); // no entry written

    unawaited(host.nav.push<void>('goal/goa'));
    await host.settle(t);
    expect(find.text('Spent'), findsOneWidget);
    await t.scrollUntilVisible(find.textContaining('Flight'), 150);
    expect(find.textContaining('Flight'), findsOneWidget);
    await tap(t, 'Unlink');
    await tap(t, 'Unlink');
    expect(host.goalsRepository!.state.value.links, isEmpty);
    await t.tap(find.byTooltip('Back'));
    await host.settle(t);
    expect(host.nav.current, 'goals');
    await host.close(t);
  });

  testWidgets('Add a purchase from the goal: pick entry, partial amount, over-limit refused', (t) async {
    await boot(t);
    unawaited(host.nav.push<void>('goal/goa'));
    await host.settle(t);
    await tap(t, 'Add a purchase');
    await tap(t, '1970-04-11 · Flight');
    final field = find.byType(TextField);
    await t.enterText(field, '200000');
    await t.pump();
    expect(t.widget<FilledButton>(find.widgetWithText(FilledButton, 'Link')).onPressed, isNull);
    await t.enterText(field, '6000');
    await t.pump();
    await tap(t, 'Link');
    final s = host.goalsRepository!.state.value;
    expect(s.links.single.amountMinor, 600000);
    expect(host.nav.current, 'goal/goa');
    await host.close(t);
  });

  test('editor action: id, label and only expenses and income', () {
    final a = linkToGoalAction();
    expect((a.id, a.label), ('goal-link', 'Link to goal'));
    expect(a.appliesTo!(_tx('e', TxType.expense, 1, '')), isTrue);
    expect(a.appliesTo!(_tx('i', TxType.income, 1, '')), isTrue);
    expect(a.appliesTo!(_tx('t', TxType.transfer, 1, '')), isFalse);
  });

  test('routes registered without a bar, tab More', () {
    for (final name in ['goal/x', 'goal/x/link', 'goalLink']) {
      final spec = RouteTable.specOf(name);
      expect((spec.bar, spec.tab), (false, 'more'), reason: name);
    }
  });
}
