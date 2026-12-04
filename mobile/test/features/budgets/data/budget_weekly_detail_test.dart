import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/core/platform/orbit_platform.dart';
import 'package:orbit/core/utils/dates.dart';
import 'package:orbit/features/budgets/data/budget_alerts.dart';
import 'package:orbit/features/budgets/data/budget_engine.dart';
import 'package:orbit/features/budgets/domain/budget_plan.dart';
import 'package:orbit/features/investments/domain/investment_model.dart';
import 'package:orbit/features/shared_money/domain/personal_report.dart';
import 'package:orbit/features/shared_money/domain/shared_model.dart';
import 'package:orbit/shared/ledger/domain/ledger_view.dart';
import 'package:orbit/shared/ledger/domain/models.dart';
import 'package:orbit/shared/ledger/domain/periods.dart';

import '../../investments/fixture.dart';
import 'budget_monthly_detail_test.dart' as fx;

BudgetPlan weekly({
  int start = monday,
  BudgetBasis basis = BudgetBasis.ledger,
}) => const BudgetPlan.legacy('b').copyWith(kind: BudgetPeriodKind.weekly, weekStartDay: start, basis: basis);

void main() {
  final today = LocalDate(2026, 11, 10);
  for (final (key, start, end, weekday) in [
    ('20261109', '2026-11-09', '2026-11-16', monday),
    ('20261108', '2026-11-08', '2026-11-15', sunday),
    ('20261228', '2026-12-28', '2027-01-04', monday),
    ('20261227', '2026-12-27', '2027-01-03', sunday),
    ('20240226', '2024-02-26', '2024-03-04', monday),
    ('20240225', '2024-02-25', '2024-03-03', sunday),
  ]) {
    test('exact $weekday week $key keeps boundaries, amount and route identity', () {
      final first = fx.day(start), last = fx.day(end);
      final engine = fx.canonicalEngine(
        fx.data([
          fx.expense('first', start, 1000),
          fx.expense('last', last.minusDays(1).toString(), 500),
          fx.expense('next', end, 9000),
          fx.expense('old', first.minusDays(1).toString(), 9000),
        ]),
        plans: {'b': weekly(start: weekday)},
      );
      final detail = engine.detailForKey('b', key, today)!;
      expect(detail.summary.period, Period(first, last));
      expect(detail.summary.periodKey, key);
      expect(detail.summary.used, 1500);
      expect(
        detail.entries!.map((e) => e.sourceTxId),
        unorderedEquals(['first', 'last']),
      );
      expect(detail.summary.detailRoute, 'budget/b/$key');
      expect(
        engine.periodKey(
          fx.overall,
          engine.nextPeriod(fx.overall, detail.summary.period),
        ),
        '${last.year.toString().padLeft(4, '0')}${last.month.toString().padLeft(2, '0')}${last.day.toString().padLeft(2, '0')}',
      );
    });
  }

  final invalid = [
    '',
    '202611',
    '2026-11',
    '2026-11-09',
    '2026119',
    '202611090',
    '20261108',
    '20261110',
    '20260229',
    '20240230',
    '20261309',
    '20260009',
    '20261100',
    '20261131',
    ' 20261109',
    '20261109 ',
    '+20261109',
    '2026a109',
    '20261109.0',
  ];
  for (final key in invalid) {
    test(
      'weekly detail refuses $key without normalizing a different period',
      () {
        final engine = fx.canonicalEngine(fx.data([]), plans: {'b': weekly()});
        expect(engine.detailForKey('b', key, today), isNull);
      },
    );
  }

  test('configured week start is rechecked; monthly formats/callers remain monthly', () {
    final data = fx.data([fx.expense('one', '2026-11-10', 500)]);
    final mon = fx.canonicalEngine(data, plans: {'b': weekly()});
    final sun = fx.canonicalEngine(data, plans: {'b': weekly(start: sunday)});
    expect(mon.detailForKey('b', '20261109', today), isNotNull);
    expect(sun.detailForKey('b', '20261109', today), isNull);
    expect(sun.detailForKey('b', '20261108', today), isNotNull);
    final monthly = fx.canonicalEngine(data);
    expect(monthly.detailForKey('b', '20261109', today), isNull);
    for (final key in ['202611', '2026-11']) {
      expect(
        monthly.detailForKey('b', key, today)!.summary.used,
        monthly.monthlyDetail('b', YearMonth(2026, 11), today)!.summary.used,
      );
    }
    expect(mon.monthlyDetail('b', YearMonth(2026, 11), today), isNull);
  });

  test('weekly override and chained carry use the same effective limits as the summary', () {
    final plan = weekly()
        .copyWith(carryUnused: true, rolloverFrom: fx.day('2026-11-02'))
        .withWeekAmount(fx.day('2026-11-09'), 14000, 10000);
    final engine = fx.canonicalEngine(
      fx.data([
        fx.expense('prior', '2026-11-03', 3000),
        fx.expense('current', '2026-11-10', 11000),
      ]),
      plans: {'b': plan},
    );
    final detail = engine.detailForKey('b', '20261109', today)!;
    expect(
      (detail.summary.limit, detail.summary.carried, detail.summary.used),
      (21000, 7000, 11000),
    );
    expect(detail.summary.limit, engine.summaries(today).single.limit);
    final next = engine.detailForKey('b', '20261116', today)!.summary;
    expect((next.limit, next.carried), (20000, 10000));
  });

  test('both bases reuse canonical share amount/date/owner and preserve virtual identity', () {
    final shared = SharedSnapshot(
      parties: const [
        SharedParty(id: 'p', name: 'Friend', kind: PartyKind.person),
      ],
      items: [
        SharedItem(
          id: 'virtual',
          title: 'Lunch',
          kind: SharedKind.bill,
          payerPartyId: 'p',
          date: fx.day('2026-11-10').startOfDayEpochMs,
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
    final data = fx.data([fx.expense('ordinary', '2026-11-11', 500)]);
    for (final basis in BudgetBasis.values) {
      final engine = fx.canonicalEngine(
        data,
        shared: shared,
        plans: {'b': weekly(basis: basis)},
      );
      final detail = engine.detailForKey('b', '20261109', today)!;
      expect(detail.summary.used, basis == BudgetBasis.ledger ? 500 : 3500);
      if (basis == BudgetBasis.personalShare) {
        final row = detail.entries!.singleWhere((e) => e.sourceTxId == null);
        final original = (engine.inputs.personal as PersonalReady).entries.singleWhere((e) => e.itemId == 'virtual');
        expect(row.personal, same(original));
        expect(
          (row.id, row.date, row.amount),
          (original.id, LocalDate(2026, 11, 10), 3000),
        );
      }
    }
  });

  test('weekly detail excludes actual investment legs on both bases using canonical ownership', () {
    final (investments, data) = Fixture().run([
      Fixture.units(
        TradeSide.buy,
        fx.day('2026-11-09').startOfDayEpochMs,
        '10',
        '100',
        fee: 2000,
      ),
      Fixture.units(
        TradeSide.sell,
        fx.day('2026-11-10').startOfDayEpochMs,
        '10',
        '90',
        fee: 1000,
      ),
    ]);
    final ledger = data.copyWith(
      budgets: [fx.overall],
      txs: [
        ...data.txs,
        fx.expense(
          'ordinary',
          '2026-11-11',
          4000,
          account: 'wallet',
          category: 'fees',
        ),
      ],
    );
    for (final basis in BudgetBasis.values) {
      final engine = fx.canonicalEngine(
        ledger,
        investments: investments,
        plans: {'b': weekly(basis: basis)},
      );
      expect(engine.inputs.excludedTxIds, isNotEmpty);
      final detail = engine.detailForKey('b', '20261109', today)!;
      expect(detail.summary.used, 4000);
      expect(detail.entries!.map((e) => e.sourceTxId), ['ordinary']);
    }
  });

  test('unavailable is null, and implied weekly Total does not gain a detail route', () {
    final engine = fx.canonicalEngine(
      fx.data([]),
      plans: {'b': weekly(basis: BudgetBasis.personalShare)},
    );
    final unavailable = BudgetEngine(
      BudgetInputs(
        view: engine.inputs.view,
        plans: engine.inputs.plans,
        personal: const PersonalUnavailable('Review records'),
      ),
    ).detailForKey('b', '20261109', today)!;
    expect(unavailable.summary.used, isNull);
    expect(unavailable.entries, isNull);
    const category = Budget(
      id: 'cat',
      categoryId: 'food',
      amount: 10000,
      sortOrder: 0,
    );
    final implied = fx.canonicalEngine(
      fx.data([], budgets: [category]),
      plans: {
        'cat': const BudgetPlan.legacy('cat').copyWith(kind: BudgetPeriodKind.weekly),
      },
    );
    expect(implied.summaries(today).first.isImpliedTotal, isTrue);
    expect(
      implied.detailForKey(LedgerView.impliedTotal, '20261109', today),
      isNull,
    );
    expect(engine.detailForKey('missing', '20261109', today), isNull);
  });

  test('weekly alert payload has exact start and unchanged 80/100 replacement/privacy identity', () {
    final engine = fx.canonicalEngine(fx.data([]), plans: {'b': weekly()});
    final summary = engine.summaries(today).single;
    final first = alertNotification(
      summary,
      BudgetMark('b', summary.period.start, 80),
    );
    final last = alertNotification(
      summary,
      BudgetMark('b', summary.period.start, 100),
    );
    expect(first.route, 'budget/b/20261109');
    expect(OrbitNotifications.isRoute(first.route), isTrue);
    expect(first.key, last.key);
    expect(last.key, 'budget-b-2026-11-09');
    expect(last.text, 'Total Budget has reached its limit for this period');
    expect(OrbitNotifications.isSafeText(last.text), isTrue);
  });
}
