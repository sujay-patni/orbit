// F3 slice 4: list progress and edit settings (period, basis, rollover, alerts). Synthetic data only.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/core/database/orbit_database.dart' show BudgetRecordRow;
import 'package:orbit/core/utils/dates.dart';
import 'package:orbit/features/budgets/data/budget_store.dart';
import 'package:orbit/features/budgets/domain/budget_plan.dart';
import 'package:orbit/features/budgets/domain/budget_records.dart';
import 'package:orbit/features/budgets/presentation/budget_settings_section.dart';
import 'package:orbit/shared/ledger/domain/models.dart';

import '../../more/more_test_host.dart';

LocalDate d(String s) => LocalDate.parse(s);

const cash = Account(id: 'cash', name: 'Cash', groupId: 'g', currency: 'INR', hidden: false, sortOrder: 0);
const cashGroup = AccountGroup(id: 'g', name: 'Cash group', kind: GroupKind.cash, sortOrder: 0);
const food = Category(id: 'food', name: 'Food', type: TxType.expense, parentId: null, sortOrder: 0, archived: false);
const foodBudget = Budget(id: 'fb', categoryId: 'food', amount: 1000000, sortOrder: 1);

Tx spendToday(String id, int minor) {
  final now = DateTime.now();
  final at = DateTime(now.year, now.month, now.day, 12).millisecondsSinceEpoch;
  return Tx(
    id: id,
    type: TxType.expense,
    date: at,
    accountId: 'cash',
    categoryId: 'food',
    amount: minor,
    note: id,
    createdAt: at,
    updatedAt: at,
  );
}

void main() {
  group('BudgetSettingsEdits', () {
    const legacy = BudgetPlan.legacy('b');
    test('monthly keeps the chosen start day; null follows the app setting', () {
      expect(BudgetSettingsEdits.monthly(legacy, 25).monthStartDay, 25);
      expect(BudgetSettingsEdits.monthly(legacy.copyWith(monthStartDay: 5), null).monthStartDay, isNull);
    });
    test('weekly stores the asked amount from this week, keyed on the week start', () {
      final p = BudgetSettingsEdits.weekly(legacy, DateTime.sunday, 250000, d('2026-11-12')); // Thursday
      expect(p.kind, BudgetPeriodKind.weekly);
      expect(p.weekStartDay, 7);
      expect(p.weekAmounts, {d('2026-11-08'): 250000});
      expect(p.weekAmountFor(d('2026-11-15'), 999), 250000);
    });
    test('moving the week start re-keys amounts', () {
      final p = BudgetSettingsEdits.weekly(legacy, 1, 100, d('2026-11-12'));
      expect(BudgetSettingsEdits.weekStart(p, 7).weekAmounts, {d('2026-11-08'): 100});
    });
    test('rollover starts at the current period, keeps its start, clears when both are off', () {
      final on = BudgetSettingsEdits.rollover(legacy, unused: true, periodStart: d('2026-11-01'));
      expect(on.rolloverFrom, d('2026-11-01'));
      final both = BudgetSettingsEdits.rollover(on, overspend: true, periodStart: d('2026-12-01'));
      expect(both.rolloverFrom, d('2026-11-01'));
      final off = BudgetSettingsEdits.rollover(
        BudgetSettingsEdits.rollover(both, unused: false, periodStart: d('2026-12-01')),
        overspend: false,
        periodStart: d('2026-12-01'),
      );
      expect(off.rollover, isFalse);
      expect(off.rolloverFrom, isNull);
    });
    test('alerts use the approved 80% and 100%', () {
      final p = BudgetSettingsEdits.alerts(legacy.copyWith(thresholds: [50]), true);
      expect(p.alertsOn, isTrue);
      expect(p.thresholds, [80, 100]);
      expect(BudgetSettingsEdits.alerts(p, false).alertsOn, isFalse);
    });
  });

  /// Scrolls [f] to the middle of the editor (clear of the bottom bar), then taps it.
  Future<void> tapCentered(WidgetTester t, MoreTestHost host, Finder f) async {
    await t.scrollUntilVisible(f, 150, scrollable: find.byType(Scrollable).first);
    await Scrollable.ensureVisible(t.element(f), alignment: 0.5);
    await t.pumpAndSettle();
    await t.tap(f);
    await host.settle(t);
  }

  Future<BudgetRecords> records(WidgetTester t, MoreTestHost host) async =>
      (await t.runAsync(() => BudgetStore.load(host.db)))!;

  testWidgets(
    'editor saves basis, alerts and rollover as F3 settings; a legacy budget starts from today\'s behaviour',
    (t) async {
      final host = MoreTestHost();
      await host.boot(
        t,
        route: 'budgetEdit/fb',
        withShared: true,
        accounts: const [cash],
        groups: const [cashGroup],
        categories: const [food],
        budgets: const [foodBudget],
      );
      await host.settle(t);
      expect(find.text('Monthly · Ledger · no rollover · alerts off'), findsOneWidget);
      await t.tap(find.text('Budget settings'));
      await host.settle(t);
      expect(find.text('Period'), findsOneWidget);
      expect((await records(t, host)).plans, isEmpty);

      await t.tap(find.text('Your share'));
      await host.settle(t);
      var plan = (await records(t, host)).plans['fb']!;
      expect(plan.basis, BudgetBasis.personalShare);
      expect(plan.kind, BudgetPeriodKind.monthly);
      expect(plan.monthStartDay, isNull); // legacy: app setting kept

      await tapCentered(t, host, find.byKey(const Key('budget-alerts')));
      await tapCentered(t, host, find.byKey(const Key('budget-carry-unused')));
      plan = (await records(t, host)).plans['fb']!;
      expect(plan.alertsOn, isTrue);
      expect(plan.carryUnused, isTrue);
      expect(plan.rolloverFrom, isNotNull);
      expect(find.textContaining('Carrying since'), findsOneWidget);
      expect(find.text('Monthly · Your share · carries unused · alerts on'), findsOneWidget);
      await host.close(t);
    },
  );

  testWidgets('switching to Weekly asks the weekly amount; Cancel keeps Monthly', (t) async {
    final host = MoreTestHost();
    await host.boot(
      t,
      route: 'budgetEdit/fb',
      withShared: true,
      accounts: const [cash],
      groups: const [cashGroup],
      categories: const [food],
      budgets: const [foodBudget],
    );
    await host.settle(t);
    await t.tap(find.text('Budget settings'));
    await host.settle(t);
    await t.tap(find.text('Weekly'));
    await host.settle(t);
    await t.tap(find.text('CANCEL'));
    await host.settle(t);
    expect((await records(t, host)).plans, isEmpty);

    await t.tap(find.text('Weekly'));
    await host.settle(t);
    await t.enterText(find.byType(TextField).last, '2500');
    await t.tap(find.text('OK'));
    await host.settle(t);
    final plan = (await records(t, host)).plans['fb']!;
    expect(plan.kind, BudgetPeriodKind.weekly);
    expect(plan.weekAmountFor(LocalDate.today().previousOrSame(plan.weekStartDay), 0), 250000);
    await t.scrollUntilVisible(find.text('This week'), 150, scrollable: find.byType(Scrollable).first);
    expect(find.text('Default weekly budget'), findsOneWidget);
    expect(find.text('This week'), findsOneWidget);
    expect(find.text('Default Budget'), findsNothing);
    await host.close(t);
  });

  testWidgets('deleting a budget removes its settings and alerts in the same save', (t) async {
    final host = MoreTestHost();
    await host.boot(
      t,
      route: 'budgetEdit/fb',
      withShared: true,
      accounts: const [cash],
      groups: const [cashGroup],
      categories: const [food],
      budgets: const [foodBudget],
      seed: () async {
        final plan = const BudgetPlan.legacy('fb').copyWith(alertsOn: true);
        await host.db
            .into(host.db.budgetRecords)
            .insert(BudgetRecordRow(recordKey: 'plan:fb', json: BudgetRecordCodec.planJson(plan)));
        await host.db
            .into(host.db.budgetRecords)
            .insert(BudgetRecordRow(recordKey: 'mark:fb:2026-11-01:80', json: BudgetRecordCodec.markJson()));
      },
    );
    await host.settle(t);
    await t.tap(find.byTooltip('Delete budget'));
    await host.settle(t);
    await t.tap(find.text('Delete').last);
    await host.settle(t);
    expect(host.store.state.budgets, isEmpty);
    final left = await records(t, host);
    expect(left.plans, isEmpty);
    expect(left.marks, isEmpty);
    await host.close(t);
  });

  testWidgets('Budgets list shows used of limit, days left and basis; none shows the setup row', (t) async {
    final host = MoreTestHost();
    await host.boot(
      t,
      route: 'budgets',
      withShared: true,
      accounts: const [cash],
      groups: const [cashGroup],
      categories: const [food],
      budgets: const [foodBudget],
      txs: [spendToday('t1', 300000)],
    );
    await host.settle(t);
    final line = find.byKey(const ValueKey('budget-progress-fb'));
    expect(line, findsOneWidget);
    expect(find.descendant(of: line, matching: find.textContaining('Used ₹3,000')), findsOneWidget);
    expect(find.descendant(of: line, matching: find.textContaining('Ledger')), findsOneWidget);
    expect(find.descendant(of: line, matching: find.byType(LinearProgressIndicator)), findsOneWidget);
    await host.close(t);

    final empty = MoreTestHost();
    await empty.boot(t, route: 'budgets', withShared: true);
    await empty.settle(t);
    expect(find.byKey(const Key('budgets-setup-row')), findsOneWidget);
    await empty.close(t);
  });
}
