import 'dart:async';

// Wave 15: deterministic monthly list -> alert -> detail agreement, synthetic data only.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/core/database/orbit_database.dart' show BudgetRecordRow, SharedSourceRecordRow;
import 'package:orbit/core/design_system/charts.dart';
import 'package:orbit/core/design_system/components.dart';
import 'package:orbit/core/platform/orbit_platform.dart';
import 'package:orbit/core/preferences/settings.dart';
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

final today = LocalDate(2026, 11, 10);
const cash = Account(
  id: 'cash',
  name: 'Cash',
  groupId: 'g',
  currency: 'INR',
  hidden: false,
  sortOrder: 0,
);
const group = AccountGroup(
  id: 'g',
  name: 'Bank',
  kind: GroupKind.bank,
  sortOrder: 0,
);
const food = Category(
  id: 'food',
  name: 'Food',
  type: TxType.expense,
  parentId: null,
  sortOrder: 0,
  archived: false,
);
const profit = Category(
  id: 'profit',
  name: 'Profit',
  type: TxType.income,
  parentId: null,
  sortOrder: 1,
  archived: false,
);
const charges = Category(
  id: 'charges',
  name: 'Trading charges',
  type: TxType.expense,
  parentId: null,
  sortOrder: 2,
  archived: false,
);
const budget = Budget(id: 'b', categoryId: null, amount: 1000000, sortOrder: 0);
Tx expense(String id, String date, int amount) => Tx(
  id: id,
  type: TxType.expense,
  date: LocalDate.parse(date).startOfDayEpochMs,
  accountId: 'cash',
  categoryId: 'food',
  amount: amount,
  note: id,
  createdAt: 1,
  updatedAt: 1,
);

class _Notifier implements BudgetNotifier {
  final posts = <({String key, String title, String text, String route})>[];
  @override
  Future<NotificationStatus> status() async => NotificationStatus.allowed;
  @override
  Future<bool> requestPermission() => throw StateError('An alert must never request permission');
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
    BudgetPlan plan, {
    Settings settings = const Settings(),
    SharedSnapshot shared = const SharedSnapshot(),
    List<Tx>? txs,
    bool hidden = false,
  }) async {
    final host = MoreTestHost();
    await host.boot(
      t,
      route: 'budgets',
      withShared: true,
      hidden: hidden,
      accounts: [cash],
      groups: [group],
      categories: [food, profit, charges],
      budgets: [budget],
      txs:
          txs ??
          [
            expense('Dinner source', '2026-10-20', 900000),
            expense('Outside period', '2026-11-20', 500000),
          ],
      testRoutes: {'budgets': (_, _) => BudgetScreen(today: today)},
      seed: () async {
        host.runtime.settings.value = settings;
        await host.runtime.settingsStore.saveChecked(settings);
        await host.db
            .into(host.db.budgetRecords)
            .insert(
              BudgetRecordRow(
                recordKey: 'plan:b',
                json: BudgetRecordCodec.planJson(plan),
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
    final personal = PersonalReportState.of(
      host.runtime,
    ).forLedger(host.store.state) as PersonalReady;
    final records = (await t.runAsync(() => BudgetStore.load(host.db)))!;
    return (budgetDataFrom(
      ledger: host.store.state,
      personal: personal,
      legs: InvestmentLegsReady(personal.investmentLegs!),
      records: records,
    ) as BudgetDataReady).engine;
  }

  List<String> cells(WidgetTester t) =>
      t.widgetList<SummaryCell>(find.byType(SummaryCell)).map((s) => s.value).toList();

  for (final basis in BudgetBasis.values) {
    testWidgets(
      'custom start 14: list, posted alert and real detail agree on $basis',
      (t) async {
        final shared = SharedSnapshot(
          parties: const [
            SharedParty(id: 'p', name: 'Friend', kind: PartyKind.person),
          ],
          items: [
            SharedItem(
              id: 'dinner',
              title: 'Dinner share',
              kind: SharedKind.bill,
              date: LocalDate(2026, 10, 20).startOfDayEpochMs,
              currency: 'INR',
              total: 900000,
              ownShare: 850000,
              sourceTxId: 'Dinner source',
              categoryId: 'food',
            ),
          ],
          debts: const [
            SharedDebt(
              id: 'd',
              itemId: 'dinner',
              partyId: 'p',
              direction: DebtDirection.receive,
              principal: 50000,
            ),
          ],
        );
        final host = await boot(
          t,
          const BudgetPlan.legacy('b').copyWith(
            monthStartDay: 14,
            basis: basis,
            alertsOn: true,
            notify: true,
          ),
          shared: shared,
        );
        final current = await engine(t, host);
        final summary = current.summaries(today).single;
        final used = basis == BudgetBasis.ledger ? '₹9,000.00' : '₹8,500.00';
        expect(
          find.descendant(
            of: find.byKey(const ValueKey('budget-progress-b')),
            matching: find.textContaining('Used $used'),
          ),
          findsOneWidget,
        );
        final fake = _Notifier();
        await t.runAsync(
          () => checkBudgetAlerts(
            host.runtime,
            current,
            today,
            generation: 0,
            notifier: fake,
          ),
        );
        final post = fake.posts.single;
        expect(post.route, summary.detailRoute);
        expect(post.route, 'budget/b/2026-10');
        expect(post.key, 'budget-b-2026-10-14');
        expect(post.text, isNot(contains(used)));
        // The progress line opens the same destination as the notification.
        await t.tap(find.byKey(const ValueKey('budget-progress-b')));
        await host.settle(t);
        expect(host.nav.current, post.route);
        expect(
          find.text(
            '14 Oct – 13 Nov 2026 · ${basis == BudgetBasis.ledger ? 'Ledger' : 'Your share'}',
          ),
          findsOneWidget,
        );
        expect(cells(t), [
          '₹10,000.00',
          used,
          basis == BudgetBasis.ledger ? '₹1,000.00' : '₹1,500.00',
        ]);
        expect(find.text('Outside period'), findsNothing);
        await host.close(t);
      },
    );
  }

  testWidgets(
    'app-level start without override opens its evaluated month and carries the effective limit',
    (t) async {
      final host = await boot(
        t,
        const BudgetPlan.legacy('b').copyWith(carryUnused: true, rolloverFrom: LocalDate(2026, 9, 14)),
        settings: const Settings(monthStartDay: 14),
        txs: [
          expense('Previous', '2026-09-20', 300000),
          expense('Current', '2026-10-20', 900000),
        ],
      );
      final current = await engine(t, host);
      final summary = current.summaries(today).single;
      expect(summary.limit, 1700000);
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('b')),
          matching: find.text('₹17,000.00'),
        ),
        findsOneWidget,
      );
      unawaited(host.nav.push<void>(summary.detailRoute));
      await host.settle(t);
      expect(cells(t), ['₹17,000.00', '₹9,000.00', '₹8,000.00']);
      expect(t.widget<LineChart>(find.byType(LineChart)).points[9].$2, 1700000);
      await host.close(t);
    },
  );

  for (final hidden in [false, true]) {
    testWidgets(
      'virtual Your-share row keeps date, amount, identity and owner navigation (hidden=$hidden)',
      (t) async {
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
              date: LocalDate(2026, 10, 23).startOfDayEpochMs,
              currency: 'INR',
              total: 900000,
              ownShare: 850000,
              categoryId: 'food',
            ),
          ],
          debts: const [
            SharedDebt(
              id: 'd',
              itemId: 'virtual',
              partyId: 'p',
              direction: DebtDirection.pay,
              principal: 850000,
            ),
          ],
        );
        final host = await boot(
          t,
          const BudgetPlan.forNewBudget('b').copyWith(monthStartDay: 14),
          shared: shared,
          txs: [],
          hidden: hidden,
        );
        final current = await engine(t, host);
        final detail = current.monthlyDetail('b', YearMonth(2026, 10), today)!;
        final counted = detail.entries!.single;
        unawaited(host.nav.push<void>(detail.summary.detailRoute));
        await host.settle(t);
        final row = find.byKey(ValueKey('budget-entry-${counted.id}'));
        await t.scrollUntilVisible(
          row,
          150,
          scrollable: find.byType(Scrollable).first,
        );
        expect(find.byType(TxRow), findsNothing);
        expect(
          find.descendant(of: row, matching: find.text('Friend paid lunch')),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: row,
            matching: find.text(hidden ? '••••' : '₹8,500.00'),
          ),
          findsOneWidget,
        );
        if (hidden) expect(find.textContaining('₹8,500'), findsNothing);
        expect(
          t.widgetList<DayHeader>(find.byType(DayHeader)).map((h) => (h.day, h.expense)),
          [(LocalDate(2026, 10, 23), 850000)],
        );
        await t.tap(row);
        await host.settle(t);
        expect(host.nav.current, 'people?item=virtual');
        await host.close(t);
      },
    );
  }

  testWidgets(
    'known canonical trading charge legs stay out of Ledger list and detail',
    (t) async {
      final host = await boot(
        t,
        const BudgetPlan.legacy('b').copyWith(monthStartDay: 14),
      );
      host.store.guards = CompositeGuards([TradingGuards(host.db)]);
      final repo = TradingRepository(
        host.store,
        clock: () => LocalDate(2026, 10, 20).startOfDayEpochMs,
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
        at: LocalDate(2026, 10, 20).startOfDayEpochMs + seq,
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
      final current = await engine(t, host);
      final owned = TradingRecords.ownedTxIds((await t.runAsync(repo.load))!);
      expect(owned, hasLength(3));
      expect(current.inputs.excludedTxIds, containsAll(owned));
      final summary = current.summaries(today).single;
      expect(summary.used, 900000);
      unawaited(host.nav.push<void>(summary.detailRoute));
      await host.settle(t);
      expect(cells(t), ['₹10,000.00', '₹9,000.00', '₹1,000.00']);
      for (final id in owned) {
        expect(find.byKey(ValueKey(id)), findsNothing);
      }
      await host.close(t);
    },
  );

  testWidgets(
    'Ledger converted counted amount keeps the real entry destination',
    (t) async {
      final foreign = expense(
        'Foreign',
        '2026-10-20',
        8500,
      ).copyWith(currency: 'USD', originalAmount: 1.0);
      final host = await boot(
        t,
        const BudgetPlan.legacy('b').copyWith(monthStartDay: 14),
        txs: [foreign],
      );
      unawaited(host.nav.push<void>('budget/b/2026-10'));
      await host.settle(t);
      final row = find.byKey(const ValueKey('Foreign'));
      await t.scrollUntilVisible(
        row,
        150,
        scrollable: find.byType(Scrollable).first,
      );
      expect(
        find.descendant(of: row, matching: find.text('₹85.00')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: row, matching: find.textContaining(r'$')),
        findsNothing,
      );
      await t.tap(row);
      await host.settle(t);
      expect(host.nav.current, 'edit/Foreign');
      await host.close(t);
    },
  );

  testWidgets(
    'weekly notification opens exact detail and both history aliases remain compatible',
    (t) async {
      final host = await boot(
        t,
        const BudgetPlan.legacy('b').copyWith(kind: BudgetPeriodKind.weekly),
      );
      final summary = (await engine(t, host)).summaries(today).single;
      final post = alertNotification(
        summary,
        BudgetMark('b', summary.period.start, 80),
      );
      expect(post.route, 'budget/b/${summary.periodKey}');
      expect(OrbitNotifications.isRoute(post.route), isTrue);
      unawaited(host.nav.push<void>(post.route));
      await host.settle(t);
      expect(find.byType(BudgetDetailScreen), findsOneWidget);
      expect(find.text('Money'), findsOneWidget);
      host.nav.key.currentState!.pop();
      await host.settle(t);
      unawaited(host.nav.push<void>('budget-history/b'));
      await host.settle(t);
      expect(find.byType(BudgetHistoryScreen), findsOneWidget);
      host.nav.key.currentState!.pop();
      await host.settle(t);
      unawaited(host.nav.push<void>('budgetHistory/b'));
      await host.settle(t);
      expect(find.byType(BudgetHistoryScreen), findsOneWidget);
      await host.close(t);
    },
  );

  testWidgets(
    'damaged canonical input shows unavailable instead of legacy zero totals',
    (t) async {
      final host = await boot(t, const BudgetPlan.forNewBudget('b'));
      await t.runAsync(
        () =>
            host.db.into(host.db.sharedSourceRecords).insert(const SharedSourceRecordRow(recordKey: 'bad', json: '{}')),
      );
      unawaited(host.nav.push<void>('budget/b/2026-11'));
      await host.settle(t);
      expect(find.byType(SummaryCell), findsNothing);
      expect(
        find.byKey(const Key('budget-detail-unavailable')),
        findsOneWidget,
      );
      await host.close(t);
    },
  );
}
