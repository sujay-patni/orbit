import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/core/database/orbit_database.dart' show BudgetRecordRow, SharedSourceRecordRow;
import 'package:orbit/core/design_system/charts.dart';
import 'package:orbit/core/design_system/components.dart';
import 'package:orbit/core/platform/orbit_platform.dart';
import 'package:orbit/core/utils/dates.dart';
import 'package:orbit/core/utils/exact_decimal.dart';
import 'package:orbit/features/budgets/data/budget_alerts.dart';
import 'package:orbit/features/budgets/data/budget_engine.dart';
import 'package:orbit/features/budgets/data/budget_store.dart';
import 'package:orbit/features/budgets/domain/budget_plan.dart';
import 'package:orbit/features/budgets/domain/budget_records.dart';
import 'package:orbit/features/budgets/presentation/budget_data.dart';
import 'package:orbit/features/budgets/presentation/budget_history_screen.dart';
import 'package:orbit/features/budgets/presentation/budget_screens.dart';
import 'package:orbit/features/investments/data/investment_legs.dart';
import 'package:orbit/features/shared_money/data/personal_report_state.dart';
import 'package:orbit/features/shared_money/data/shared_store.dart';
import 'package:orbit/features/shared_money/domain/personal_report.dart';
import 'package:orbit/features/shared_money/domain/shared_model.dart';
import 'package:orbit/features/trading/data/trading_guard.dart';
import 'package:orbit/features/trading/data/trading_records.dart';
import 'package:orbit/features/trading/data/trading_repository.dart';
import 'package:orbit/features/trading/domain/engine/contract.dart';
import 'package:orbit/features/trading/domain/engine/fill.dart';
import 'package:orbit/features/trading/domain/trading_model.dart';
import 'package:orbit/shared/ledger/data/ledger_store.dart';
import 'package:orbit/shared/ledger/domain/models.dart';

import '../../more/more_test_host.dart';
import 'budget_monthly_consistency_test.dart' as fx;

final today = LocalDate(2026, 11, 10);
BudgetPlan plan({int start = monday, BudgetBasis basis = BudgetBasis.ledger}) => const BudgetPlan.legacy('b').copyWith(
  kind: BudgetPeriodKind.weekly,
  weekStartDay: start,
  basis: basis,
);

class _Notifier implements BudgetNotifier {
  final posts = <({String key, String title, String text, String route})>[];
  @override
  Future<NotificationStatus> status() async => NotificationStatus.allowed;
  @override
  Future<bool> requestPermission() => throw StateError('No permission request from alert checks');
  @override
  Future<bool> post({
    required String key,
    required String title,
    required String text,
    required String route,
  }) async {
    posts.add((key: key, title: title, text: text, route: route));
    return true;
  }
}

void main() {
  Future<MoreTestHost> boot(
    WidgetTester t,
    BudgetPlan value, {
    String route = 'budgets',
    List<Tx> txs = const [],
    SharedSnapshot shared = const SharedSnapshot(),
    bool hidden = false,
    Budget budget = fx.budget,
  }) async {
    final host = MoreTestHost();
    await host.boot(
      t,
      route: route,
      withShared: true,
      hidden: hidden,
      accounts: [fx.cash],
      groups: [fx.group],
      categories: [fx.food, fx.profit, fx.charges],
      budgets: [budget],
      txs: txs,
      testRoutes: {
        'budgets': (_, _) => BudgetScreen(today: today),
        'budgetHistory/{id}': (_, r) => BudgetHistoryScreen(id: r.params['id']!, today: today),
        'budget-history/{id}': (_, r) => BudgetHistoryScreen(id: r.params['id']!, today: today),
      },
      seed: () async {
        await host.db
            .into(host.db.budgetRecords)
            .insert(
              BudgetRecordRow(
                recordKey: 'plan:b',
                json: BudgetRecordCodec.planJson(value),
              ),
            );
        await host.db.transaction(() => SharedStore(host.db).put(shared));
      },
    );
    await host.settle(t);
    return host;
  }

  Future<BudgetEngine> engine(WidgetTester t, MoreTestHost host) async {
    await host.settle(t);
    final report = PersonalReportState.of(
      host.runtime,
    ).forLedger(host.store.state) as PersonalReady;
    final records = (await t.runAsync(() => BudgetStore.load(host.db)))!;
    return (budgetDataFrom(
      ledger: host.store.state,
      personal: report,
      legs: InvestmentLegsReady(report.investmentLegs!),
      records: records,
    ) as BudgetDataReady).engine;
  }

  List<String> cells(WidgetTester t) =>
      t.widgetList<SummaryCell>(find.byType(SummaryCell)).map((w) => w.value).toList();

  testWidgets(
    'list, 80/100 alert payload and detail open the same exact week',
    (t) async {
      final host = await boot(
        t,
        plan().copyWith(alertsOn: true, notify: true),
        txs: [
          fx.expense('Counted', '2026-11-10', 900000),
          fx.expense('Next week', '2026-11-16', 999999),
        ],
      );
      final n = _Notifier();
      final before = await engine(t, host);
      expect(
        (await t.runAsync(
          () => checkBudgetAlerts(
            host.runtime,
            before,
            today,
            generation: 0,
            notifier: n,
          ),
        ))!.map((m) => m.percent),
        [80],
      );
      await t.runAsync(
        () => host.store.saveBudget(fx.budget.copyWith(amount: 800000)),
      );
      final after = await engine(t, host);
      expect(
        (await t.runAsync(
          () => checkBudgetAlerts(
            host.runtime,
            after,
            today,
            generation: 0,
            notifier: n,
          ),
        ))!.map((m) => m.percent),
        [100],
      );
      final claimed = await engine(t, host);
      expect(
        await t.runAsync(
          () => checkBudgetAlerts(
            host.runtime,
            claimed,
            today,
            generation: 0,
            notifier: n,
          ),
        ),
        isEmpty,
      );
      expect(n.posts, hasLength(2));
      expect(n.posts.map((p) => p.key).toSet(), {'budget-b-2026-11-09'});
      expect(n.posts.map((p) => p.route).toSet(), {'budget/b/20261109'});
      expect(OrbitNotifications.isSafeText(n.posts.last.text), isTrue);
      expect(OrbitNotifications.isRoute(n.posts.last.route), isTrue);
      await host.settle(t);
      await t.tap(find.byKey(const ValueKey('budget-progress-b')));
      await host.settle(t);
      expect(host.nav.current, n.posts.last.route);
      expect(find.text('9 Nov – 15 Nov 2026 · Ledger'), findsOneWidget);
      expect(cells(t), ['₹8,000.00', '₹9,000.00', '−₹1,000.00']);
      expect(find.byKey(const ValueKey('Next week')), findsNothing);
      await host.close(t);
    },
  );

  testWidgets(
    'Monday weekly arrows keep per-instance state across tabs and Back resets it',
    (t) async {
      final host = await boot(t, plan(), route: 'budget/b/20261228');
      final first = t.state(find.byType(BudgetDetailScreen));
      expect(find.text('28 Dec – 3 Jan 2027'), findsOneWidget);
      await t.tap(find.bySemanticsLabel('Next'));
      await host.settle(t);
      expect(find.text('4 Jan – 10 Jan 2027'), findsOneWidget);
      unawaited(host.nav.push<void>('budget/b/20261228'));
      await host.settle(t);
      await t.tap(find.bySemanticsLabel('Previous'));
      await host.settle(t);
      expect(find.text('21 Dec – 27 Dec 2026'), findsOneWidget);
      host.nav.openTab('home');
      await host.settle(t);
      expect(first.mounted, isFalse);
      host.nav.openTab('more');
      await host.settle(t);
      expect(find.text('21 Dec – 27 Dec 2026'), findsOneWidget);
      await t.tap(find.byTooltip('Back'));
      await host.settle(t);
      expect(find.text('4 Jan – 10 Jan 2027'), findsOneWidget);
      await t.tap(find.byTooltip('Back'));
      await host.settle(t);
      unawaited(host.nav.push<void>('budget/b/20261228'));
      await host.settle(t);
      expect(find.text('28 Dec – 3 Jan 2027'), findsOneWidget);
      await host.close(t);
    },
  );

  testWidgets(
    'Sunday leap-week navigation and weekly overrides/carry use evaluated limits',
    (t) async {
      final weekly = plan(start: sunday)
          .copyWith(carryUnused: true, rolloverFrom: LocalDate(2024, 2, 18))
          .withWeekAmount(LocalDate(2024, 2, 25), 14000, 10000);
      final host = await boot(
        t,
        weekly,
        budget: fx.budget.copyWith(amount: 10000),
        route: 'budget/b/20240225',
        txs: [
          fx.expense('Prior', '2024-02-20', 3000),
          fx.expense('Leap day', '2024-02-29', 11000),
        ],
      );
      expect(find.text('25 Feb – 2 Mar 2024'), findsOneWidget);
      expect(cells(t), ['₹210.00', '₹110.00', '₹100.00']);
      expect(t.widget<LineChart>(find.byType(LineChart)).points.last.$2, 21000);
      await t.tap(find.bySemanticsLabel('Next'));
      await host.settle(t);
      expect(find.text('3 Mar – 9 Mar 2024'), findsOneWidget);
      expect(cells(t).first, '₹200.00');
      await t.tap(find.bySemanticsLabel('Previous'));
      await host.settle(t);
      expect(cells(t).first, '₹210.00');
      await host.close(t);
    },
  );

  testWidgets(
    'invalid/wrong-kind/wrong-start routes leave without normalizing or throwing',
    (t) async {
      final host = await boot(t, plan());
      for (final key in [
        '202611',
        '2026-11',
        '20261108',
        '20261110',
        '20260229',
        '20240229',
        '20261309',
        'not-a-date',
        ' 20261109',
      ]) {
        unawaited(host.nav.push<void>('budget/b/${Uri.encodeComponent(key)}'));
        await host.settle(t);
        expect(host.nav.current, 'budgets', reason: key);
        expect(t.takeException(), isNull, reason: key);
      }
      unawaited(host.nav.push<void>('budget/b/20261109'));
      await host.settle(t);
      await t.runAsync(
        () => BudgetStore(
          host.runtime,
          expectedDatasetGeneration: 0,
        ).savePlan(plan(start: sunday)),
      );
      await host.settle(t);
      expect(
        host.nav.current,
        'budgets',
        reason: 'changed week start cannot normalize the open Monday key',
      );
      await t.runAsync(
        () => BudgetStore(
          host.runtime,
          expectedDatasetGeneration: 0,
        ).savePlan(const BudgetPlan.legacy('b')),
      );
      await host.settle(t);
      unawaited(host.nav.push<void>('budget/b/20261109'));
      await host.settle(t);
      expect(host.nav.current, 'budgets');
      unawaited(host.nav.push<void>('budget/b/2026-11'));
      await host.settle(t);
      expect(find.text('Nov 2026'), findsOneWidget);
      await host.close(t);
    },
  );

  testWidgets(
    'both history aliases link a weekly row to its exact eight-digit detail',
    (t) async {
      final host = await boot(t, plan());
      for (final route in ['budget-history/b', 'budgetHistory/b']) {
        unawaited(host.nav.push<void>(route));
        await host.settle(t);
        final row = find.byKey(const ValueKey('history-20261102'));
        await t.scrollUntilVisible(
          row,
          150,
          scrollable: find.byType(Scrollable).first,
        );
        await t.tap(row);
        await host.settle(t);
        expect(host.nav.current, 'budget/b/20261102');
        expect(find.text('2 Nov – 8 Nov 2026 · Ledger'), findsOneWidget);
        await t.tap(find.byTooltip('Back'));
        await host.settle(t);
        expect(find.byType(BudgetHistoryScreen), findsOneWidget);
        await t.tap(find.byTooltip('Back'));
        await host.settle(t);
      }
      await host.close(t);
    },
  );

  final shared = SharedSnapshot(
    parties: const [
      SharedParty(id: 'p', name: 'Friend', kind: PartyKind.person),
    ],
    items: [
      SharedItem(
        id: 'virtual',
        title: 'Friend paid lunch',
        kind: SharedKind.bill,
        payerPartyId: 'p',
        date: today.startOfDayEpochMs,
        currency: 'INR',
        total: 9000,
        ownShare: 3000,
        categoryId: 'food',
      ),
    ],
    debts: const [
      SharedDebt(
        id: 'd',
        itemId: 'virtual',
        partyId: 'p',
        direction: DebtDirection.pay,
        principal: 3000,
      ),
    ],
  );

  for (final hidden in [false, true]) {
    testWidgets(
      'weekly virtual own share keeps amount/date/identity/owner (hidden=$hidden)',
      (t) async {
        final host = await boot(
          t,
          plan(basis: BudgetBasis.personalShare),
          shared: shared,
          hidden: hidden,
          route: 'budget/b/20261109',
          txs: [fx.expense('Ordinary', '2026-11-11', 500)],
        );
        final detail = (await engine(
          t,
          host,
        )).detailForKey('b', '20261109', today)!;
        expect(detail.summary.used, 3500);
        final counted = detail.entries!.singleWhere(
          (e) => e.sourceTxId == null,
        );
        final row = find.byKey(ValueKey('budget-entry-${counted.id}'));
        await t.scrollUntilVisible(
          row,
          150,
          scrollable: find.byType(Scrollable).first,
        );
        expect(
          find.descendant(
            of: row,
            matching: find.text(hidden ? '••••' : '₹30.00'),
          ),
          findsOneWidget,
        );
        expect(find.byType(TxRow), findsNothing);
        expect(
          t.widgetList<DayHeader>(find.byType(DayHeader)).any((h) => h.day == today && h.expense == 3000),
          isTrue,
        );
        if (hidden) expect(find.textContaining('₹'), findsNothing);
        await t.tap(row);
        await host.settle(t);
        expect(host.nav.current, 'people?item=virtual');
        await host.close(t);
      },
    );
  }

  for (final basis in BudgetBasis.values) {
    testWidgets(
      'weekly $basis detail excludes canonical trading rows and retains source navigation',
      (t) async {
        final host = await boot(
          t,
          plan(basis: basis),
          shared: shared,
          txs: [fx.expense('Ordinary', '2026-11-11', 500)],
        );
        host.store.guards = CompositeGuards([TradingGuards(host.db)]);
        final repo = TradingRepository(
          host.store,
          clock: () => today.startOfDayEpochMs,
        );
        const setup = TradingSetup(
          id: 'broker',
          walletAccountId: 'cash',
          profitCategoryId: 'profit',
          lossCategoryId: 'food',
          chargesCategoryId: 'charges',
        );
        Fill fill(String id, Side side, int price, int seq) => Fill(
          id: id,
          contract: Contract.equity('SYNTHETIC'),
          side: side,
          product: Product.intraday,
          quantity: ExactDecimal.one,
          price: ExactDecimal.fromInt(price),
          at: today.startOfDayEpochMs + seq,
          seq: seq,
          charges: Charges(25),
        );
        expect(
          await t.runAsync(
            () => repo.recordFill(0, setup, fill('buy', Side.buy, 100, 0)),
          ),
          isA<Saved>(),
        );
        expect(
          await t.runAsync(
            () => repo.recordFill(0, setup, fill('sell', Side.sell, 110, 1)),
          ),
          isA<Saved>(),
        );
        final model = await engine(t, host);
        final owned = TradingRecords.ownedTxIds((await t.runAsync(repo.load))!);
        expect(model.inputs.excludedTxIds, containsAll(owned));
        final detail = model.detailForKey('b', '20261109', today)!;
        expect(detail.summary.used, basis == BudgetBasis.ledger ? 500 : 3500);
        expect(
          detail.entries!.any((e) => owned.contains(e.sourceTxId)),
          isFalse,
        );
        unawaited(host.nav.push<void>(detail.summary.detailRoute));
        await host.settle(t);
        final row = find.byKey(
          ValueKey(
            basis == BudgetBasis.ledger ? 'Ordinary' : 'budget-entry-actual:Ordinary',
          ),
        );
        await t.scrollUntilVisible(
          row,
          150,
          scrollable: find.byType(Scrollable).first,
        );
        await t.tap(row);
        await host.settle(t);
        expect(host.nav.current, 'edit/Ordinary');
        await host.close(t);
      },
    );
  }

  testWidgets(
    'unavailable weekly data never renders guessed zero totals or rows',
    (t) async {
      final host = await boot(t, plan(basis: BudgetBasis.personalShare));
      await t.runAsync(
        () =>
            host.db.into(host.db.sharedSourceRecords).insert(const SharedSourceRecordRow(recordKey: 'bad', json: '{}')),
      );
      unawaited(host.nav.push<void>('budget/b/20261109'));
      await host.settle(t);
      expect(
        find.byKey(const Key('budget-detail-unavailable')),
        findsOneWidget,
      );
      expect(find.byType(SummaryCell), findsNothing);
      expect(find.byType(DayHeader), findsNothing);
      host.nav.key.currentState!.pop();
      await host.settle(t);
      unawaited(host.nav.push<void>('budget/b/20261110'));
      await host.settle(t);
      expect(
        host.nav.current,
        'budgets',
        reason: 'wrong week start still refuses when canonical spending is unavailable',
      );
      await host.close(t);
    },
  );
}
