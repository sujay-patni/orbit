import 'dart:async';

// F3 alerts slice: opt-in notifications through R0b's helper. Synthetic data only.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/app/route_table.dart';
import 'package:orbit/core/database/orbit_database.dart' show BudgetRecordRow;
import 'package:orbit/core/platform/orbit_platform.dart';
import 'package:orbit/core/utils/dates.dart';
import 'package:orbit/features/budgets/data/budget_alerts.dart';
import 'package:orbit/features/budgets/data/budget_engine.dart';
import 'package:orbit/features/budgets/data/budget_store.dart';
import 'package:orbit/features/budgets/domain/budget_plan.dart';
import 'package:orbit/features/budgets/domain/budget_records.dart';
import 'package:orbit/features/budgets/presentation/budget_settings_section.dart';
import 'package:orbit/features/shared_money/domain/personal_report.dart';
import 'package:orbit/shared/ledger/domain/models.dart';

import '../../more/more_test_host.dart';

const cash = Account(id: 'cash', name: 'Cash', groupId: 'g', currency: 'INR', hidden: false, sortOrder: 0);
const cashGroup = AccountGroup(id: 'g', name: 'Cash group', kind: GroupKind.cash, sortOrder: 0);
const food = Category(id: 'food', name: 'Food', type: TxType.expense, parentId: null, sortOrder: 0, archived: false);
const foodBudget = Budget(id: 'fb', categoryId: 'food', amount: 1000000, sortOrder: 1); // ₹10,000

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

class FakeNotifier implements BudgetNotifier {
  NotificationStatus state = NotificationStatus.allowed;
  bool grant = true;
  int requests = 0;
  final posts = <({String key, String title, String text, String route})>[];
  @override
  Future<NotificationStatus> status() async => state;
  @override
  Future<bool> requestPermission() async {
    requests++;
    if (grant) state = NotificationStatus.allowed;
    return grant;
  }

  @override
  Future<bool> post({required String key, required String title, required String text, required String route}) async {
    posts.add((key: key, title: title, text: text, route: route));
    return true;
  }
}

void main() {
  late FakeNotifier fake;
  setUp(() => BudgetNotifier.current = fake = FakeNotifier());

  Future<void> tapCentered(WidgetTester t, MoreTestHost host, Finder f) async {
    await t.scrollUntilVisible(f, 150, scrollable: find.byType(Scrollable).first);
    await Scrollable.ensureVisible(t.element(f), alignment: 0.5);
    await t.pumpAndSettle();
    await t.tap(f);
    await host.settle(t);
  }

  Future<BudgetRecords> records(WidgetTester t, MoreTestHost host) async =>
      (await t.runAsync(() => BudgetStore.load(host.db)))!;
  Future<void> seedPlan(MoreTestHost host, BudgetPlan plan) => host.db
      .into(host.db.budgetRecords)
      .insertOnConflictUpdate(BudgetRecordRow(recordKey: 'plan:fb', json: BudgetRecordCodec.planJson(plan)));

  Future<Set<BudgetMark>> check(WidgetTester t, MoreTestHost host) async {
    final r = await records(t, host);
    final engine = BudgetEngine(
      BudgetInputs(
        view: host.store.state,
        personal: const PersonalReady([], 'INR'),
        plans: r.plans,
        marks: r.marks,
      ),
    );
    return (await t.runAsync(
      () => checkBudgetAlerts(
        host.runtime,
        engine,
        LocalDate.today(),
        generation: host.runtime.datasetGeneration.value,
        notifier: fake,
      ),
    ))!;
  }

  Future<MoreTestHost> boot(
    WidgetTester t, {
    String route = 'budgets',
    List<Tx> txs = const [],
    BudgetPlan? plan,
  }) async {
    final host = MoreTestHost();
    await host.boot(
      t,
      route: route,
      withShared: true,
      accounts: const [cash],
      groups: const [cashGroup],
      categories: const [food],
      budgets: const [foodBudget],
      txs: txs,
      seed: plan == null ? null : () => seedPlan(host, plan),
    );
    await host.settle(t);
    return host;
  }

  test('alerts and notifications are off by default', () {
    for (final p in [const BudgetPlan.legacy('b'), const BudgetPlan.forNewBudget('b')]) {
      expect(p.alertsOn, isFalse);
      expect(p.notify, isFalse);
    }
    expect(BudgetSettingsEdits.alerts(const BudgetPlan.legacy('b'), true).notify, isFalse);
    expect(
      BudgetSettingsEdits.alerts(const BudgetPlan.legacy('b').copyWith(alertsOn: true, notify: true), false).notify,
      isFalse,
    );
  });

  testWidgets('a budget with no settings over its limit raises nothing', (t) async {
    final host = await boot(t, txs: [spendToday('t1', 1200000)]);
    expect(await check(t, host), isEmpty);
    expect(fake.posts, isEmpty);
    expect((await records(t, host)).marks, isEmpty);
    expect(find.byKey(const ValueKey('budget-alert-fb')), findsNothing);
    await host.close(t);
  });

  testWidgets('each threshold fires once per period; in-app only unless notify is on; tap opens the budget', (t) async {
    final on = const BudgetPlan.legacy('fb').copyWith(alertsOn: true, thresholds: BudgetPlan.defaultThresholds);
    final host = await boot(t, txs: [spendToday('t1', 850000)], plan: on);
    // In-app only: a mark, no notification.
    expect((await check(t, host)).map((m) => m.percent), [80]);
    expect(fake.posts, isEmpty);
    await t.runAsync(() => host.db.delete(host.db.budgetRecords).go());
    await t.runAsync(() => seedPlan(host, on.copyWith(notify: true)));
    expect((await check(t, host)).map((m) => m.percent), [80]); // opted in: 80% posted
    await host.settle(t);
    expect(find.text('Alert: 80% used this period'), findsOneWidget);
    expect(await check(t, host), isEmpty); // same threshold, same period: never again

    // Opted in: only the newly crossed 100% is posted, once.
    await t.runAsync(() => seedPlan(host, on.copyWith(notify: true)));
    await t.runAsync(
      () => host.store.saveBudget(const Budget(id: 'fb', categoryId: 'food', amount: 800000, sortOrder: 1)),
    );
    await host.settle(t);
    expect((await check(t, host)).map((m) => m.percent), [100]);
    expect(await check(t, host), isEmpty);
    expect(fake.posts, hasLength(2));
    // 80% then 100%: same key, so Android shows one notification, now with the 100% text.
    expect(fake.posts.first.text, 'Food has used 80% of its limit');
    expect({for (final p in fake.posts) p.key}, hasLength(1));
    final post = fake.posts.last;
    expect(post.text, 'Food has reached its limit for this period');
    expect(OrbitNotifications.isSafeText(post.text), isTrue);
    expect(fake.requests, 0); // checking never asks for permission

    // Tap route: the budget's current period, a known route with the bar.
    final month = YearMonth.from(LocalDate.today());
    expect(post.route, 'budget/fb/$month');
    expect(post.key, 'budget-fb-${LocalDate.today().withDayOfMonth(1)}');
    expect(RouteTable.match(RouteSettings(name: post.route)), isNotNull);
    unawaited(host.nav.push<void>(post.route));
    await host.settle(t);
    expect(find.textContaining('Food'), findsWidgets);
    await host.close(t);
  });

  testWidgets('permission is asked only from "Also notify on this phone"; refused keeps it off', (t) async {
    fake.state = NotificationStatus.permissionNeeded;
    fake.grant = false;
    final host = await boot(t, route: 'budgetEdit/fb');
    await t.tap(find.text('Budget settings'));
    await host.settle(t);
    expect(find.byKey(const Key('budget-notify')), findsNothing); // only once alerts are on
    await tapCentered(t, host, find.byKey(const Key('budget-alerts')));
    expect(fake.requests, 0); // turning alerts on does not ask
    expect((await records(t, host)).plans['fb']!.notify, isFalse);

    await tapCentered(t, host, find.byKey(const Key('budget-notify')));
    expect(fake.requests, 1);
    expect((await records(t, host)).plans['fb']!.notify, isFalse);
    expect(find.textContaining('permission was not given'), findsOneWidget);

    fake.grant = true;
    await tapCentered(t, host, find.byKey(const Key('budget-notify')));
    expect(fake.requests, 2);
    expect((await records(t, host)).plans['fb']!.notify, isTrue);
    expect(find.text('Monthly · Ledger · no rollover · alerts on, notified'), findsOneWidget);
    await host.close(t);
  });
}
