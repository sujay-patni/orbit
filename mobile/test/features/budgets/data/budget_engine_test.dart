// F3 budget engine, synthetic data only (PLAN 0.5 F3 section 7).
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/core/preferences/settings.dart';
import 'package:orbit/core/utils/dates.dart';
import 'package:orbit/features/budgets/data/budget_engine.dart';
import 'package:orbit/features/budgets/domain/budget_plan.dart';
import 'package:orbit/features/shared_money/domain/personal_report.dart';
import 'package:orbit/features/shared_money/domain/shared_model.dart';
import 'package:orbit/features/shared_money/domain/shared_read_model.dart';
import 'package:orbit/shared/ledger/domain/budgets.dart';
import 'package:orbit/shared/ledger/domain/ledger_view.dart';
import 'package:orbit/shared/ledger/domain/models.dart';
import 'package:orbit/shared/ledger/domain/periods.dart';

import '../../shared_money/report_test_inputs.dart';

int r(int rupees) => rupees * 100;
LocalDate d(String s) => LocalDate.parse(s);
int at(String s) => d(s).startOfDayEpochMs;

const bank = Account(id: 'bank', name: 'Synthetic bank', groupId: 'g', currency: 'INR', hidden: false, sortOrder: 0);
const card = Account(
  id: 'card',
  name: 'Synthetic card',
  groupId: 'cards',
  currency: 'INR',
  hidden: false,
  sortOrder: 1,
  paymentDay: 5,
);
const inr = [Currency(code: 'INR', name: 'Rupee', symbol: '₹', rate: 1, main: true)];
Category cat(String id, [String? parent]) =>
    Category(id: id, name: id, type: 'expense', parentId: parent, sortOrder: 0, archived: false);
final cats = [cat('food'), cat('snacks', 'food'), cat('travel'), cat('rent'), cat('shopping')];

Tx spend(String id, String day, int rupees, String? category, {String account = 'bank'}) => Tx(
  id: id,
  type: TxType.expense,
  date: at(day),
  accountId: account,
  amount: r(rupees),
  categoryId: category,
  createdAt: 1,
  updatedAt: 1,
);

Budget budget(String id, String? category, int rupees, {int order = 0, String periods = ''}) =>
    Budget(id: id, categoryId: category, amount: r(rupees), sortOrder: order, periods: periods);

LedgerView view(List<Tx> txs, List<Budget> budgets, {Settings settings = const Settings()}) => LedgerView(
  accounts: const [bank, card],
  categories: cats,
  txs: txs,
  currencies: inr,
  budgets: budgets,
  settings: settings,
  loaded: true,
);

PersonalReport ready(List<PersonalReportEntry> e) => PersonalReady(e, 'INR');
PersonalReportEntry share(String id, String day, int rupees, String? category, [String? tx]) =>
    PersonalReportEntry(id, at(day), category, id, Flow(0, r(rupees)), tx, null);

BudgetEngine engine(
  LedgerView v, {
  PersonalReport personal = const PersonalLoading(),
  Map<String, BudgetPlan> plans = const {},
  Set<String> excluded = const {},
  Set<BudgetMark> marks = const {},
}) => BudgetEngine(BudgetInputs(view: v, personal: personal, plans: plans, excludedTxIds: excluded, marks: marks));

/// The October example in PLAN 2.1.
final october = [
  spend('f1', '2026-10-03', 5000, 'food'),
  spend('f2', '2026-10-09', 2200, 'snacks'),
  spend('t1', '2026-10-12', 4600, 'travel'),
  spend('r1', '2026-10-01', 18000, 'rent'),
  spend('s1', '2026-10-20', 3100, 'shopping', account: 'card'),
];

void main() {
  group('legacy parity', () {
    for (final display in [Settings.cardAtTime, Settings.cardLumpSum]) {
      for (final withTotal in [true, false]) {
        test('no settings record gives budgetLines ($display, explicit total $withTotal)', () {
          final budgets = [
            if (withTotal) budget('all', null, 40000),
            budget('b-food', 'food', 9000, order: 1),
            budget('b-travel', 'travel', 4000, order: 2),
          ];
          final txs = [
            ...october,
            spend('old', '2026-09-30', 700, 'food'),
            spend('cardpay', '2026-10-25', 0, null), // zero amount is never counted
            Tx(
              id: 'pay',
              type: TxType.transfer,
              date: at('2026-10-15'),
              accountId: 'bank',
              toAccountId: 'card',
              amount: r(900),
              createdAt: 1,
              updatedAt: 1,
            ),
          ];
          for (final startDay in [1, 25]) {
            final v = view(
              txs,
              budgets,
              settings: Settings(cardDisplay: display, monthStartDay: startDay),
            );
            final month = YearMonth(2026, 10);
            final lines = v.budgetLines(month);
            final date = monthPeriod(month, v.settings).start.plusDays(3);
            final sums = engine(v).summaries(date);
            expect(
              sums.map((s) => (s.budgetId, s.label, s.limit, s.used)),
              lines.map((l) => (l.id, l.label, l.budget, l.used)),
            );
            expect(sums.first.period, monthPeriod(month, v.settings));
            expect(sums.every((s) => s.basis == BudgetBasis.ledger), isTrue);
          }
        });
      }
    }

    test('month overrides stay in the core budgets rows', () {
      final b = budget('b-food', 'food', 9000).withMonthAmount(YearMonth(2026, 10), r(12000));
      final e = engine(view(october, [b]));
      expect(e.summaries(d('2026-10-05')).last.limit, r(12000));
      expect(e.summaries(d('2026-11-05')).last.limit, r(9000));
    });
  });

  group('limits and other spending (PLAN 2.1)', () {
    final budgets = [
      budget('all', null, 40000),
      budget('b-food', 'food', 9000, order: 1),
      budget('b-travel', 'travel', 4000, order: 2),
    ];
    final e = engine(view(october, budgets));
    final s = {for (final x in e.summaries(d('2026-10-21'))) x.budgetId: x};

    test('categories count subcategories; overall counts everything once', () {
      expect(s['b-food']!.used, r(7200));
      expect(s['b-food']!.percent, 80);
      expect(s['b-food']!.status, BudgetStatus.near);
      expect(s['b-travel']!.over, r(600));
      expect(s['b-travel']!.status, BudgetStatus.over);
      expect(s['all']!.used, r(32900));
      expect(s['all']!.percent, 82);
      expect(s['all']!.remaining, r(7100));
    });

    test('other spending is categories without a budget', () {
      final p = s['all']!.period;
      expect(e.otherSpending(BudgetBasis.ledger, p), r(21100));
      expect(e.otherEntries(BudgetBasis.ledger, p)!.map((x) => x.id), unorderedEquals(['r1', 's1']));
    });

    test('days left and pace', () {
      expect(s['all']!.daysLeft, 11); // 21..31 Oct
      expect(s['all']!.perDayLeft, r(7100) ~/ 11);
      expect(s['b-travel']!.perDayLeft, isNull);
    });

    test('category limits above the overall warn only within one period group', () {
      final over = engine(
        view(october, [budget('all', null, 10000), ...budgets.skip(1), budget('b-rent', 'rent', 20000)]),
      );
      expect(over.categoryExcess(d('2026-10-05')), r(23000));
      final weekly = engine(
        view(october, [budget('all', null, 10000), ...budgets.skip(1), budget('b-rent', 'rent', 20000)]),
        plans: {
          'b-rent': const BudgetPlan(budgetId: 'b-rent', kind: BudgetPeriodKind.weekly, basis: BudgetBasis.ledger),
        },
      );
      expect(weekly.categoryExcess(d('2026-10-05')), r(3000));
      expect(engine(view(october, budgets)).categoryExcess(d('2026-10-05')), 0);
    });

    test('no overall: implied total sums one group only', () {
      final cats = budgets.skip(1).toList();
      expect(engine(view(october, cats)).summaries(d('2026-10-05')).first.budgetId, LedgerView.impliedTotal);
      final mixed = engine(
        view(october, cats),
        plans: {
          'b-travel': const BudgetPlan(budgetId: 'b-travel', kind: BudgetPeriodKind.weekly, basis: BudgetBasis.ledger),
        },
      );
      expect(mixed.summaries(d('2026-10-05')).map((x) => x.budgetId), ['b-food', 'b-travel']);
    });

    test('investment and trading entries are left out (decision F)', () {
      final txs = [...october, spend('loss', '2026-10-10', 1200, 'shopping'), spend('fee', '2026-10-10', 40, null)];
      final x = engine(view(txs, budgets), excluded: {'loss', 'fee'});
      expect(x.summaries(d('2026-10-21')).first.used, r(32900));
    });
  });

  group('periods (PLAN 2.2)', () {
    final b = budget('b', 'food', 1000);
    BudgetEngine withPlan(BudgetPlan p, {Settings settings = const Settings()}) =>
        engine(view(const [], [b], settings: settings), plans: {'b': p});

    test('calendar month for new budgets, also when the app month starts on the 25th', () {
      final e = withPlan(const BudgetPlan.forNewBudget('b'), settings: const Settings(monthStartDay: 25));
      expect(e.periodOf(b, d('2026-12-31')), Period(d('2026-12-01'), d('2027-01-01')));
      expect(e.periodKey(b, e.periodOf(b, d('2026-12-31'))), '202612');
    });

    test('start on the 25th, labelled by the month it ends in', () {
      final e = withPlan(const BudgetPlan(budgetId: 'b', monthStartDay: 25));
      final p = e.periodOf(b, d('2026-10-26'));
      expect(p, Period(d('2026-10-25'), d('2026-11-25')));
      expect(e.periodKey(b, p), '202611');
      expect(e.periodForKey(b, '202611'), p);
    });

    test('start on the 31st clamps in February', () {
      final e = withPlan(const BudgetPlan(budgetId: 'b', monthStartDay: 31));
      expect(e.periodOf(b, d('2027-02-15')), Period(d('2027-01-31'), d('2027-02-28')));
      expect(e.periodOf(b, d('2027-03-01')), Period(d('2027-02-28'), d('2027-03-31')));
    });

    test('legacy budgets follow the app month and its weekend rule', () {
      const s = Settings(monthStartDay: 10, monthStartWeekend: Settings.weekendPrevFriday);
      final e = engine(view(const [], [b], settings: s));
      expect(e.periodOf(b, d('2026-10-12')), monthPeriod(YearMonth(2026, 10), s));
      expect(e.periodOf(b, d('2026-10-12')).start, d('2026-10-09')); // 10 Oct 2026 is a Saturday
    });

    test('weekly Monday and Sunday, across the year end', () {
      final mon = withPlan(const BudgetPlan(budgetId: 'b', kind: BudgetPeriodKind.weekly));
      expect(mon.periodOf(b, d('2026-10-15')), Period(d('2026-10-12'), d('2026-10-19')));
      expect(mon.periodOf(b, d('2027-01-01')), Period(d('2026-12-28'), d('2027-01-04')));
      expect(mon.periodKey(b, mon.periodOf(b, d('2027-01-01'))), '20261228');
      final sun = withPlan(const BudgetPlan(budgetId: 'b', kind: BudgetPeriodKind.weekly, weekStartDay: sunday));
      expect(sun.periodOf(b, d('2026-10-15')), Period(d('2026-10-11'), d('2026-10-18')));
    });

    test('route keys: YYYYMM for monthly, a week start YYYYMMDD for weekly, anything else null', () {
      final m = withPlan(const BudgetPlan.forNewBudget('b'));
      expect(m.periodForKey(b, '202610'), Period(d('2026-10-01'), d('2026-11-01')));
      for (final bad in ['20261012', '202613', '2026-10', '', 'abcdef', '-20610']) {
        expect(m.periodForKey(b, bad), isNull, reason: bad);
      }
      final w = withPlan(const BudgetPlan(budgetId: 'b', kind: BudgetPeriodKind.weekly));
      expect(w.periodForKey(b, '20261012'), Period(d('2026-10-12'), d('2026-10-19')));
      for (final bad in ['20261013', '202610', '20261332', '20260230']) {
        expect(w.periodForKey(b, bad), isNull, reason: bad);
      }
    });

    test('Monthly review gets every weekly period overlapping the month', () {
      final e = withPlan(const BudgetPlan(budgetId: 'b', kind: BudgetPeriodKind.weekly));
      final rows = e.summariesOverlapping(Period(d('2026-10-01'), d('2026-11-01')), d('2026-11-05'));
      expect(rows.map((x) => x.periodKey), ['20260928', '20261005', '20261012', '20261019', '20261026']);
      expect(rows.every((x) => x.daysLeft == 0), isTrue);
    });
  });

  group('spending basis (PLAN 2.3)', () {
    final budgets = [budget('all', null, 40000), budget('b-food', 'food', 9000)];
    final plans = {
      'all': const BudgetPlan(budgetId: 'all'),
      'b-food': const BudgetPlan(budgetId: 'b-food'),
    };
    final personal = ready([
      share('actual:f1', '2026-10-03', 2500, 'food', 'f1'), // half of a shared bill
      share('extra:x', '2026-10-04', 600, 'snacks'), // someone else paid
      share('actual:r1', '2026-10-01', 18000, 'rent', 'r1'),
      share('actual:loss', '2026-10-10', 1200, 'shopping', 'loss'),
      share('actual:sep', '2026-09-30', 999, 'food', 'sep'),
    ]);

    test('personal share counts the report rows', () {
      final s = engine(
        view(october, budgets),
        personal: personal,
        plans: plans,
        excluded: {'loss'},
      ).summaries(d('2026-10-21'));
      expect(s.map((x) => x.used), [r(21100), r(3100)]);
      expect(s.every((x) => x.basis == BudgetBasis.personalShare), isTrue);
    });

    test('personal share equals SharedReports.personal for a ledger with no shared records', () {
      final v = view(october, budgets);
      final ledger = OrbitData(
        groups: v.groups,
        accounts: v.accounts,
        categories: v.categories,
        txs: v.txs,
        recurring: v.recurring,
        currencies: v.currencies,
        tags: v.tags,
        budgets: v.budgets,
        bookmarks: v.bookmarks,
        memos: v.memos,
      );
      final report = personalWithEmptyOwners(v, SharedReady(const SharedSnapshot(), 0, const {}, ledger));
      final period = Period(d('2026-10-01'), d('2026-11-01'));
      final expected = SharedReports.sums((report as PersonalReady).entries.where((e) => period.containsEpoch(e.date)))
          .expense;
      expect(engine(v, personal: report, plans: plans).summaries(d('2026-10-21')).first.used, expected);
    });

    for (final state in [const PersonalLoading(), const PersonalUnavailable('not ready')]) {
      test('unavailable, never zero, when the report is ${state.runtimeType}', () {
        final s = engine(view(october, budgets), personal: state, plans: plans).summaries(d('2026-10-21'));
        expect(s.map((x) => x.status), [BudgetStatus.unavailable, BudgetStatus.unavailable]);
        expect(s.map((x) => x.used), [null, null]);
        expect(s.first.remaining, isNull);
      });
    }

    test('transfers between own accounts never count; card spending follows the display setting on Ledger', () {
      final txs = [
        ...october,
        Tx(
          id: 'pay',
          type: TxType.transfer,
          date: at('2026-10-15'),
          accountId: 'bank',
          toAccountId: 'card',
          amount: r(3100),
          createdAt: 1,
          updatedAt: 1,
        ),
      ];
      expect(engine(view(txs, budgets)).summaries(d('2026-10-21')).first.used, r(32900));
      final lump = engine(view(txs, budgets, settings: const Settings(cardDisplay: Settings.cardLumpSum)));
      expect(lump.summaries(d('2026-10-21')).first.used, r(32900)); // card spend replaced by its payment
    });

    test('backdated entries change that past period only', () {
      final e = engine(view([...october, spend('late', '2026-09-20', 500, 'food')], budgets));
      expect(e.history(budgets[1], d('2026-10-21'), count: 1).single.used, r(500));
      expect(e.summaries(d('2026-10-21')).last.used, r(7200));
    });
  });

  group('weekly amounts (PLAN 2.4)', () {
    const base = 1000;
    const p = BudgetPlan(budgetId: 'b', kind: BudgetPeriodKind.weekly);

    test('this week only', () {
      final x = p.withWeekAmount(d('2026-10-12'), 1500, base);
      expect(x.weekAmountFor(d('2026-10-05'), base), 1000);
      expect(x.weekAmountFor(d('2026-10-12'), base), 1500);
      expect(x.weekAmountFor(d('2026-10-19'), base), 1000);
    });

    test('from next week on keeps weeks set on their own', () {
      final x = p.withWeekAmount(d('2026-11-02'), 700, base).withWeekDefault(d('2026-10-12'), 2000, base);
      expect(x.weekAmountFor(d('2026-10-12'), base), 1000);
      expect(x.weekAmountFor(d('2026-10-19'), base), 2000);
      expect(x.weekAmountFor(d('2026-11-02'), base), 700);
      expect(x.weekAmountFor(d('2026-11-09'), base), 2000);
    });

    test('the engine reads weekly amounts from the plan', () {
      final b = budget('b', 'food', 1000);
      final plan = p.withWeekAmount(d('2026-10-05'), r(1500), b.amount);
      final e = engine(view(october, [b]), plans: {'b': plan.copyWith(basis: BudgetBasis.ledger)});
      expect(e.summaries(d('2026-10-07')).last.limit, r(1500));
      expect(e.summaries(d('2026-10-07')).last.used, r(2200));
      expect(e.summaries(d('2026-10-14')).last.limit, r(1000));
    });
  });

  group('rollover (PLAN 2.5, chained D1)', () {
    final b = budget('b', 'food', 9000);
    BudgetEngine e(List<Tx> txs, BudgetPlan plan) => engine(view(txs, [b]), plans: {'b': plan});
    const on = BudgetPlan(budgetId: 'b', basis: BudgetBasis.ledger, monthStartDay: 1, rolloverFrom: null);
    final from = d('2026-09-01');

    test('carry unused', () {
      final x = e([spend('s', '2026-09-10', 7500, 'food')], on.copyWith(carryUnused: true, rolloverFrom: from));
      final oct = x.summaries(d('2026-10-05')).last;
      expect((oct.carried, oct.limit), (r(1500), r(10500)));
    });

    test('carry overspend', () {
      final x = e([spend('s', '2026-09-10', 9800, 'food')], on.copyWith(carryOverspend: true, rolloverFrom: from));
      expect(x.summaries(d('2026-10-05')).last.limit, r(8200));
      final unusedOnly = e([
        spend('s', '2026-09-10', 9800, 'food'),
      ], on.copyWith(carryUnused: true, rolloverFrom: from));
      expect(unusedOnly.summaries(d('2026-10-05')).last.limit, r(9000));
    });

    test('three chained periods with both switches', () {
      final txs = [
        spend('a', '2026-08-10', 99999, 'food'),
        spend('s', '2026-09-10', 6000, 'food'),
        spend('o', '2026-10-10', 11000, 'food'),
      ];
      final x = e(txs, on.copyWith(carryUnused: true, carryOverspend: true, rolloverFrom: from));
      // Sep: limit 9000 (August is before the start), used 6000 → +3000. Oct: 12000, used 11000 → +1000.
      expect(x.summaries(d('2026-10-05')).last.limit, r(12000));
      expect(x.summaries(d('2026-11-05')).last.limit, r(10000));
      expect(x.summaries(d('2026-09-05')).last.carried, 0);
    });

    test('a late September entry recomputes October', () {
      final plan = on.copyWith(carryUnused: true, rolloverFrom: from);
      expect(e([spend('s', '2026-09-10', 7500, 'food')], plan).summaries(d('2026-10-05')).last.limit, r(10500));
      expect(
        e([
          spend('s', '2026-09-10', 7500, 'food'),
          spend('late', '2026-09-28', 1000, 'food'),
        ], plan).summaries(d('2026-10-05')).last.limit,
        r(9500),
      );
    });

    test('weekly chain', () {
      final w = BudgetPlan(
        budgetId: 'b',
        kind: BudgetPeriodKind.weekly,
        basis: BudgetBasis.ledger,
        carryUnused: true,
        rolloverFrom: d('2026-10-05'),
      );
      final x = engine(view([spend('s', '2026-10-06', 400, 'food')], [budget('b', 'food', 1000)]), plans: {'b': w});
      expect(x.summaries(d('2026-10-14')).last.limit, r(1600)); // 600 unused carried from the week of 5 Oct
    });
  });

  group('alerts (PLAN 2.7)', () {
    final b = budget('b', 'food', 1000);
    const plan = BudgetPlan(budgetId: 'b', basis: BudgetBasis.ledger, monthStartDay: 1, alertsOn: true);
    BudgetEngine e(int spent, {Set<BudgetMark> marks = const {}, BudgetPlan p = plan}) =>
        engine(view([spend('s', '2026-10-05', spent, 'food')], [b]), plans: {'b': p}, marks: marks);
    final oct = d('2026-10-01');

    test('fires once at each threshold', () {
      expect(e(700).newMarks(d('2026-10-20')), isEmpty);
      expect(e(800).newMarks(d('2026-10-20')), [BudgetMark('b', oct, 80)]);
      expect(e(1000).newMarks(d('2026-10-20')), [BudgetMark('b', oct, 80), BudgetMark('b', oct, 100)]);
      expect(e(1000, marks: {BudgetMark('b', oct, 80)}).newMarks(d('2026-10-20')), [BudgetMark('b', oct, 100)]);
    });

    test('no repeat after dropping under; resets next period; nothing for past periods', () {
      expect(e(500, marks: {BudgetMark('b', oct, 80)}).newMarks(d('2026-10-20')), isEmpty);
      expect(e(900, marks: {BudgetMark('b', oct, 80)}).newMarks(d('2026-10-20')), isEmpty);
      expect(e(900).newMarks(d('2026-11-02')), isEmpty); // October's spending is in the past period
    });

    test('off by default; the summary reports fired marks', () {
      expect(e(2000, p: plan.copyWith(alertsOn: false)).newMarks(d('2026-10-20')), isEmpty);
      expect(engine(view([spend('s', '2026-10-05', 2000, 'food')], [b])).newMarks(d('2026-10-20')), isEmpty);
      final s = e(
        900,
        marks: {BudgetMark('b', oct, 80), BudgetMark('b', d('2026-09-01'), 100)},
      ).summaries(d('2026-10-20')).last;
      expect(s.firedThresholds, [80]);
      expect(s.alertsOn, isTrue);
    });
  });

  group('history (PLAN 2.8)', () {
    test('past periods newest first', () {
      final b = budget('b', 'food', 9000);
      final h = engine(view([spend('a', '2026-09-03', 100, 'food'), spend('z', '2026-08-03', 200, 'food')], [b]))
          .history(b, d('2026-10-05'), count: 3);
      expect(h.map((x) => x.periodKey), ['202609', '202608', '202607']);
      expect(h.map((x) => x.used), [r(100), r(200), 0]);
    });
  });

  group('guided setup (PLAN 2.9)', () {
    final txs = [
      spend('j', '2026-07-12', 7800, 'food'),
      spend('a', '2026-08-12', 9200, 'snacks'),
      spend('s', '2026-09-12', 8400, 'food'),
      spend('o', '2026-10-02', 99999, 'food'),
      spend('r', '2026-09-01', 18000, 'rent'),
    ];
    final e = engine(view(txs, const []));

    test('last full months by name', () {
      expect(BudgetEngine.lastFullMonths(d('2026-10-15')), [
        YearMonth(2026, 7),
        YearMonth(2026, 8),
        YearMonth(2026, 9),
      ]);
      expect(BudgetEngine.lastFullMonths(d('2027-01-02'), count: 2), [YearMonth(2026, 11), YearMonth(2026, 12)]);
    });

    test('average, lowest, highest, rounded suggestion', () {
      final s = e.suggest('food', BudgetEngine.lastFullMonths(d('2026-10-15')), basis: BudgetBasis.ledger)!;
      expect(s.perMonth, [r(7800), r(9200), r(8400)]);
      expect((s.average, s.lowest, s.highest), (846667, r(7800), r(9200)));
      expect(s.suggested, r(8500));
      final all = e.suggest(null, BudgetEngine.lastFullMonths(d('2026-10-15')), basis: BudgetBasis.ledger)!;
      expect(all.suggested, r(14500)); // average ₹14,467 → ₹14,500
    });

    test('empty history and unavailable basis', () {
      final s = e.suggest('travel', [YearMonth(2026, 9)], basis: BudgetBasis.ledger)!;
      expect((s.average, s.suggested), (0, 0));
      expect(e.suggest('food', const [], basis: BudgetBasis.ledger), isNull);
      expect(e.suggest('food', [YearMonth(2026, 9)]), isNull); // personal share not loaded
    });
  });
}
