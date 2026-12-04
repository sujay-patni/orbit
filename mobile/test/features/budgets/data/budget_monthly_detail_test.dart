import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/core/platform/orbit_platform.dart';
import 'package:orbit/core/preferences/settings.dart';
import 'package:orbit/core/utils/dates.dart';
import 'package:orbit/features/budgets/data/budget_alerts.dart';
import 'package:orbit/features/budgets/data/budget_engine.dart';
import 'package:orbit/features/budgets/domain/budget_plan.dart';
import 'package:orbit/features/investments/domain/investment_model.dart';
import 'package:orbit/features/shared_money/domain/personal_report.dart';
import 'package:orbit/features/shared_money/domain/personal_report_inputs.dart';
import 'package:orbit/features/shared_money/domain/shared_model.dart';
import 'package:orbit/features/shared_money/domain/shared_read_model.dart';
import 'package:orbit/features/shared_money/domain/sources/sources_model.dart';
import 'package:orbit/features/shared_money/domain/sources/sources_read_model.dart';
import 'package:orbit/features/trading/domain/trading_model.dart';
import 'package:orbit/shared/ledger/domain/ledger_view.dart';
import 'package:orbit/shared/ledger/domain/models.dart';
import 'package:orbit/shared/ledger/domain/periods.dart';

import '../../investments/fixture.dart';

LocalDate day(String text) => LocalDate.parse(text);
Tx expense(
  String id,
  String date,
  int amount, {
  String account = 'cash',
  String category = 'food',
}) => Tx(
  id: id,
  type: TxType.expense,
  date: day(date).startOfDayEpochMs,
  accountId: account,
  categoryId: category,
  amount: amount,
  note: id,
  createdAt: 1,
  updatedAt: 1,
);
const food = Category(
  id: 'food',
  name: 'Food',
  type: TxType.expense,
  parentId: null,
  sortOrder: 0,
  archived: false,
);
const travel = Category(
  id: 'travel',
  name: 'Travel',
  type: TxType.expense,
  parentId: null,
  sortOrder: 1,
  archived: false,
);
const overall = Budget(id: 'b', categoryId: null, amount: 10000, sortOrder: 0);
OrbitData data(List<Tx> txs, {List<Budget> budgets = const [overall]}) => OrbitData(
  groups: const [
    AccountGroup(id: 'g', name: 'Bank', kind: GroupKind.bank, sortOrder: 0),
  ],
  accounts: const [
    Account(
      id: 'cash',
      name: 'Cash',
      groupId: 'g',
      currency: 'INR',
      hidden: false,
      sortOrder: 0,
    ),
  ],
  categories: const [food, travel],
  txs: txs,
  recurring: const [],
  budgets: budgets,
  currencies: const [
    Currency(code: 'INR', name: 'Rupee', symbol: '₹', rate: 1, main: true),
  ],
);
BudgetEngine canonicalEngine(
  OrbitData data, {
  Map<String, BudgetPlan> plans = const {},
  Settings settings = const Settings(),
  SharedSnapshot shared = const SharedSnapshot(),
  InvestmentSnapshot investments = const InvestmentSnapshot(),
}) {
  final view = LedgerView(
    groups: data.groups,
    accounts: data.accounts,
    categories: data.categories,
    txs: data.txs,
    budgets: data.budgets,
    currencies: data.currencies,
    settings: settings,
    loaded: true,
  );
  final report = SharedReports.personal(
    view,
    SharedReady(shared, 0, const {}, data),
    sources: SourcesReady(SourcesSnapshot.empty, data, 0),
    legs: PersonalInvestmentsReady(investments, data, 0),
    trading: TradingOwnedReady(TradingSnapshot.empty, data, 0),
  );
  expect(report, isA<PersonalReady>());
  return BudgetEngine(
    BudgetInputs(
      view: view,
      personal: report,
      plans: plans,
      excludedTxIds: (report as PersonalReady).excludedTxIds,
    ),
  );
}

void main() {
  final today = day('2026-11-10');
  final range = Period(day('2026-10-14'), day('2026-11-14'));
  final ledger = data([
    expense('before', '2026-10-13', 99999),
    expense('first', '2026-10-14', 3000),
    expense('current', '2026-11-10', 5500),
    expense('last', '2026-11-13', 100),
    expense('next', '2026-11-14', 88888),
  ]);
  for (final followApp in [false, true]) {
    test(
      'list, monthly alert and detail agree: ${followApp ? 'app start' : 'budget override'} 14',
      () {
        final engine = canonicalEngine(
          ledger,
          settings: Settings(monthStartDay: followApp ? 14 : 1),
          plans: {
            'b': const BudgetPlan.legacy('b').copyWith(monthStartDay: followApp ? null : 14, alertsOn: true),
          },
        );
        final list = engine.summaries(today).single;
        expect(list.period, range);
        expect(list.periodKey, '202610');
        expect(list.used, 8600);
        final mark = engine.newMarks(today).single;
        final alert = alertNotification(list, mark);
        expect(alert.route, 'budget/b/2026-10');
        final detail = engine.monthlyDetail(
          'b',
          YearMonth.parse(alert.route.split('/').last),
          today,
        )!;
        expect(detail.summary.period, list.period);
        expect(
          (detail.summary.used, detail.summary.limit, detail.summary.basis),
          (list.used, list.limit, list.basis),
        );
        expect(
          detail.entries!.map((e) => e.id),
          unorderedEquals(['first', 'current', 'last']),
        );
        expect(() => detail.entries!.clear(), throwsUnsupportedError);
      },
    );
  }

  test(
    'calendar and end-labelled app months keep ordinary YearMonth destinations',
    () {
      final calendar = canonicalEngine(ledger).summaries(today).single;
      expect(calendar.detailRoute, 'budget/b/2026-11');
      final custom = canonicalEngine(
        ledger,
        settings: const Settings(monthStartDay: 25),
      );
      final summary = custom.summaries(today).single;
      expect(summary.period, Period(day('2026-10-25'), day('2026-11-25')));
      expect(summary.detailRoute, 'budget/b/2026-11');
      expect(
        custom.monthlyDetail('b', YearMonth(2026, 11), today)!.summary.period,
        summary.period,
      );
    },
  );

  test('Your share keeps canonical row amount, date, identity and owner; Ledger remains gross', () {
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
          date: day('2026-10-20').startOfDayEpochMs,
          currency: 'INR',
          total: 5000,
          ownShare: 2000,
          categoryId: 'food',
        ),
      ],
      debts: const [
        SharedDebt(
          id: 'd',
          itemId: 'virtual',
          partyId: 'p',
          direction: DebtDirection.pay,
          principal: 2000,
        ),
      ],
    );
    final base = data([expense('mine', '2026-10-22', 1000)]);
    final yours = canonicalEngine(
      base,
      shared: shared,
      plans: {
        'b': const BudgetPlan.forNewBudget('b').copyWith(monthStartDay: 14),
      },
    );
    final detail = yours.monthlyDetail('b', YearMonth(2026, 10), today)!;
    final report = yours.inputs.personal as PersonalReady;
    final row = detail.entries!.singleWhere(
      (e) => e.personal!.itemId == 'virtual',
    );
    expect(
      row.personal,
      same(report.entries.singleWhere((e) => e.itemId == 'virtual')),
    );
    expect(
      (row.amount, row.date, row.sourceTxId),
      (2000, day('2026-10-20'), null),
    );
    expect(detail.summary.used, 3000);
    expect(
      canonicalEngine(
        base,
        shared: shared,
        plans: {'b': const BudgetPlan.legacy('b').copyWith(monthStartDay: 14)},
      ).monthlyDetail('b', YearMonth(2026, 10), today)!.summary.used,
      1000,
    );
  });

  test('known saved investment legs stay out of detail on both bases', () {
    final f = Fixture();
    final (investments, raw) = f.run([
      Fixture.units(
        TradeSide.buy,
        day('2026-10-18').startOfDayEpochMs,
        '10',
        '100',
        fee: 2000,
      ),
      Fixture.units(
        TradeSide.sell,
        day('2026-10-20').startOfDayEpochMs,
        '10',
        '90',
        fee: 1000,
      ),
    ]);
    final incoming = raw.copyWith(
      budgets: [overall],
      txs: [
        ...raw.txs,
        expense(
          'ordinary',
          '2026-10-22',
          4000,
          account: 'wallet',
          category: 'fees',
        ),
      ],
    );
    for (final basis in BudgetBasis.values) {
      final engine = canonicalEngine(
        incoming,
        investments: investments,
        plans: {
          'b': const BudgetPlan.legacy('b').copyWith(monthStartDay: 14, basis: basis),
        },
      );
      expect(engine.inputs.excludedTxIds, isNotEmpty);
      final detail = engine.monthlyDetail('b', YearMonth(2026, 10), today)!;
      expect(detail.summary.used, 4000);
      expect(detail.entries!.map((e) => e.sourceTxId), ['ordinary']);
    }
  });

  test('detail uses effective carry and monthly amount overrides', () {
    final engine = canonicalEngine(
      data([expense('prior', '2026-09-20', 3000)]),
      plans: {
        'b': const BudgetPlan.legacy('b').copyWith(
          monthStartDay: 14,
          carryUnused: true,
          rolloverFrom: day('2026-09-14'),
        ),
      },
    );
    final detail = engine.monthlyDetail('b', YearMonth(2026, 10), today)!;
    expect((detail.summary.carried, detail.summary.limit), (7000, 17000));
    expect(detail.summary.limit, engine.summaries(today).single.limit);
  });

  test('implied total respects matched basis/periods; unavailable never becomes zero', () {
    const categoryBudgets = [
      Budget(
        id: 'food-budget',
        categoryId: 'food',
        amount: 10000,
        sortOrder: 0,
      ),
      Budget(
        id: 'travel-budget',
        categoryId: 'travel',
        amount: 5000,
        sortOrder: 1,
      ),
    ];
    final engine = canonicalEngine(
      data([
        expense('food', '2026-11-03', 2000),
        expense('travel', '2026-11-04', 1000, category: 'travel'),
      ], budgets: categoryBudgets),
    );
    final detail = engine.monthlyDetail(
      LedgerView.impliedTotal,
      YearMonth(2026, 11),
      today,
    )!;
    expect((detail.summary.limit, detail.summary.used), (15000, 3000));
    expect(detail.entries!.map((e) => e.sourceTxId), ['food', 'travel']);
    final plans = {
      for (final b in categoryBudgets) b.id: BudgetPlan.forNewBudget(b.id),
    };
    final unavailable = BudgetEngine(
      BudgetInputs(
        view: engine.inputs.view,
        personal: const PersonalUnavailable('Review shared records'),
        plans: plans,
      ),
    );
    final missing = unavailable.monthlyDetail(
      LedgerView.impliedTotal,
      YearMonth(2026, 11),
      today,
    )!;
    expect(missing.summary.used, isNull);
    expect(missing.entries, isNull);
    expect(missing.summary.status, BudgetStatus.unavailable);
    final mixed = BudgetEngine(
      BudgetInputs(
        view: engine.inputs.view,
        personal: engine.inputs.personal,
        plans: {'food-budget': plans['food-budget']!},
      ),
    );
    expect(
      mixed.monthlyDetail(LedgerView.impliedTotal, YearMonth(2026, 11), today),
      isNull,
    );
  });

  test('weekly exact detail and 80/100 same-key public privacy are unchanged', () {
    final engine = canonicalEngine(
      data([]),
      plans: {
        'b': const BudgetPlan.legacy('b').copyWith(kind: BudgetPeriodKind.weekly),
      },
    );
    final summary = engine.summaries(today).single;
    expect(engine.monthlyDetail('b', YearMonth(2026, 11), today), isNull);
    final first = alertNotification(
      summary,
      BudgetMark('b', summary.period.start, 80),
    );
    final last = alertNotification(
      summary,
      BudgetMark('b', summary.period.start, 100),
    );
    expect(last.route, 'budget/b/${summary.periodKey}');
    expect(OrbitNotifications.isRoute(last.route), isTrue);
    expect(first.key, last.key);
    expect(last.text, 'Total Budget has reached its limit for this period');
    expect(OrbitNotifications.isSafeText(last.text), isTrue);
    expect(last.text, isNot(contains('100.00')));
  });
}
