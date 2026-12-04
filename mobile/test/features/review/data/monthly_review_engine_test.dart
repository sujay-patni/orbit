// F4 monthly review engine (PLAN.md section 6, tests 1–11). Synthetic data only.
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/core/preferences/settings.dart';
import 'package:orbit/core/utils/dates.dart';
import 'package:orbit/core/utils/exact_decimal.dart';
import 'package:orbit/features/budgets/domain/budget_plan.dart';
import 'package:orbit/features/budgets/domain/budget_records.dart';
import 'package:orbit/features/goals/domain/goal.dart';
import 'package:orbit/features/goals/domain/goal_summary.dart';
import 'package:orbit/features/investments/data/investment_legs.dart';
import 'package:orbit/features/investments/data/report/investment_pnl.dart';
import 'package:orbit/features/investments/domain/investment_model.dart';
import 'package:orbit/features/paper/data/paper_repository.dart';
import 'package:orbit/features/paper/domain/paper_engine.dart';
import 'package:orbit/features/paper/domain/paper_model.dart';
import 'package:orbit/features/paper/domain/paper_summary.dart';
import 'package:orbit/features/review/data/monthly_review_engine.dart';
import 'package:orbit/features/review/data/review_investment_model.dart';
import 'package:orbit/features/review/data/review_sources.dart';
import 'package:orbit/features/review/domain/monthly_review.dart';
import 'package:orbit/features/review/domain/review_note.dart';
import 'package:orbit/features/shared_money/data/sources/sources_month.dart';
import 'package:orbit/features/shared_money/domain/personal_report.dart';
import 'package:orbit/features/shared_money/domain/shared_model.dart';
import 'package:orbit/features/shared_money/domain/sources/sources_model.dart';
import 'package:orbit/features/trading/domain/engine/contract.dart';
import 'package:orbit/features/trading/domain/engine/fill.dart';
import 'package:orbit/shared/ledger/domain/ledger_view.dart';
import 'package:orbit/shared/ledger/domain/models.dart';
import 'package:orbit/shared/ledger/domain/periods.dart';

import '../../investments/domain/report/ipo_realised_report_test.dart' as ipo;
import '../../investments/domain/report/realised_report_test.dart' as units;
import '../../investments/fixture.dart';
import '../review_test_fixtures.dart';

void main() {
  final october = [
    tx('salary', TxType.income, 12000000, '2026-10-01', category: 'salary', note: 'Synthetic salary'),
    tx('s1', TxType.expense, 30000, '2026-10-03', category: 'food-out', note: 'SWIGGY*1234'),
    tx('s2', TxType.expense, 30000, '2026-10-09', category: 'food-out', note: 'Swiggy  #88'),
    tx('g1', TxType.expense, 50000, '2026-10-12', category: 'food', note: 'Grocer'),
    tx('fly', TxType.expense, 780000, '2026-10-20', category: 'travel', note: 'Goa flights'),
    tx('move', TxType.transfer, 500000, '2026-10-21', to: 'save'),
    tx('shop', TxType.expense, 40000, '2026-10-22', category: 'shop', note: 'Shoes'),
    tx('nocat', TxType.expense, 15000, '2026-10-23', note: 'Cash'),
  ];
  final september = [
    tx('sal9', TxType.income, 12000000, '2026-09-01', category: 'salary'),
    tx('g9', TxType.expense, 50000, '2026-09-12', category: 'food', note: 'Grocer'),
    tx('shop9', TxType.expense, 280000, '2026-09-15', category: 'shop', note: 'Jacket'),
  ];

  group('totals', () {
    test('capture attention carries only the owner count and leaves financial totals unchanged', () {
      final s = ledger([
        tx('pay', TxType.income, 100000, '2026-10-10'),
        tx('food', TxType.expense, 20000, '2026-10-11', category: 'food'),
      ]);
      final before = ready(review('2026-10', inputs(s)).summary);
      final r = review('2026-10', inputs(s, capturedWaiting: const SectionReady(2)));
      final after = ready(r.summary);
      expect(
        (after.income.minor, after.spending.minor, after.leftOver),
        (before.income.minor, before.spending.minor, before.leftOver),
      );
      final attention = r.attention.singleWhere((a) => a.kind == AttentionKind.capturedWaiting);
      expect(attention.message, '2 captured payments to review');
      expect(attention.count, 2);
      expect(attention.amount, isNull);
      expect(attention.lines, isEmpty);
      for (final state in <ReviewSection<int>>[const SectionReady(0), const SectionUnavailable('Loading…')]) {
        final r = review('2026-10', inputs(s, capturedWaiting: state));
        expect(r.attention.where((a) => a.kind == AttentionKind.capturedWaiting), isEmpty);
        expect(r.capturedWaiting, same(state));
      }
    });

    test('1. totals equal the listed lines; transfers excluded', () {
      final r = review('2026-10', inputs(ledger([...october, ...september])));
      final sum = ready(r.summary);
      expect(sum.income.minor, 12000000);
      expect(sum.spending.minor, 30000 + 30000 + 50000 + 780000 + 40000 + 15000);
      expect(sum.spending.lines.fold<int>(0, (a, l) => a + l.expense), sum.spending.minor);
      expect(sum.spending.lines.map((l) => l.txId), isNot(contains('move')));
      expect(sum.leftOver, sum.income.minor - sum.spending.minor);
      expect(sum.leftOverPercent, 92);
      expect(sum.previousSpending, 330000);
      expect(sum.averageSpending, 330000);
      expect(sum.lastYearSpending, isNull);
      expect(sum.netIncludingInvestments, isNull);
    });

    test('1. month-start day and its weekend rule decide membership', () {
      // Start day 25 (labels the period ending in the month): Sunday 25 Oct 2026 moves to Friday 23 Oct, so the
      // 23rd already belongs to the period labelled November.
      const s25 = Settings(monthStartDay: 25, monthStartWeekend: Settings.weekendPrevFriday);
      final s = ledger([
        tx('a', TxType.expense, 10000, '2026-10-22', category: 'shop'),
        tx('b', TxType.expense, 20000, '2026-10-23', category: 'shop'),
      ], settings: s25);
      expect(ready(review('2026-10', inputs(s)).summary).spending.minor, 10000);
      expect(ready(review('2026-11', inputs(s)).summary).spending.minor, 20000);
    });

    test('2. a shared bill counts only my share; the repayment counts nowhere', () {
      final s = ledger([
        tx('dinner', TxType.expense, 300000, '2026-10-05', category: 'food-out', note: 'Dinner'),
        tx('back', TxType.income, 200000, '2026-10-08', note: 'Repayment'),
      ]);
      const friend = SharedParty(id: 'p', name: 'Synthetic friend', kind: PartyKind.person);
      final shared = SharedSnapshot(
        parties: const [friend],
        items: [
          SharedItem(
            id: 'i',
            title: 'Dinner',
            kind: SharedKind.bill,
            date: day('2026-10-05'),
            currency: 'INR',
            total: 300000,
            ownShare: 100000,
            sourceTxId: 'dinner',
            categoryId: 'food-out',
          ),
        ],
        debts: const [
          SharedDebt(id: 'd', itemId: 'i', partyId: 'p', direction: DebtDirection.receive, principal: 200000),
        ],
        settlements: [
          SharedSettlement(
            id: 'st',
            partyId: 'p',
            direction: DebtDirection.receive,
            currency: 'INR',
            date: day('2026-10-08'),
            txId: 'back',
          ),
        ],
        applications: const [SharedApplication(id: 'ap', settlementId: 'st', debtId: 'd', amount: 200000)],
      );
      final r = review('2026-10', inputs(s, shared: shared));
      expect(ready(r.summary).spending.minor, 100000);
      expect(ready(r.summary).income.minor, 0);
    });
  });

  group('investments (D2-A, D9-A)', () {
    final legs = [
      tx('gain', TxType.income, 800000, '2026-10-10', account: 'demat', note: 'Gain'),
      tx('buyfee', TxType.expense, 4200, '2026-10-10', note: 'Brokerage'),
      tx('oldfee', TxType.expense, 3000, '2026-03-10', note: 'Brokerage'),
      tx('pf', TxType.income, 500000, '2026-10-01', account: 'demat', note: 'PF'),
    ];
    const leftOut = LegsReady({'gain': LeftOutKind.gain, 'buyfee': LeftOutKind.charges, 'oldfee': LeftOutKind.charges});

    test('3. exactly the left-out entries leave income and spending; a contribution stays income', () {
      final r = review('2026-10', inputs(ledger([...october, ...legs]), legs: leftOut));
      final sum = ready(r.summary);
      expect(sum.income.minor, 12000000 + 500000);
      expect(sum.income.lines.map((l) => l.txId), isNot(contains('gain')));
      expect(sum.spending.lines.map((l) => l.txId), isNot(contains('buyfee')));
      expect(sum.netIncludingInvestments, sum.leftOver + 800000 - 4200);
      final inv = ready(r.investments);
      expect(inv.byKind[LeftOutKind.gain]!.lines.single.txId, 'gain', reason: 'the left-out list stays whole');
      expect(inv.pnl, isA<SectionHidden<InvestmentPnlReady>>(), reason: 'no investment source passed');
    });

    test('3. net including investments equals the Stats net with no shared records', () {
      final s = ledger([...october, ...legs]);
      final r = review('2026-10', inputs(s, legs: leftOut));
      final (i, e) = s.statSums(s.inPeriod(r.period));
      expect(ready(r.summary).netIncludingInvestments, i - e);
    });

    test('3. investment data not ready or unavailable gives Unavailable, never totals', () {
      final s = ledger(october);
      expect(
        MonthlyReviewEngine.build(YearMonth(2026, 10), inputs(s, legs: const LegsLoading())),
        isA<ReviewLoading>(),
      );
      final r = review('2026-10', inputs(s, legs: const LegsUnavailable('Investments need attention.')));
      expect(r.summary, isA<SectionUnavailable<ReviewSummary>>());
      expect(r.investments, isA<SectionUnavailable<InvestmentsSummary>>());
      expect(r.attention.single.kind, AttentionKind.investmentsUnavailable);
    });

    // PLAN section 3 Investments row (F8 part, tax off): F8's InvestmentPnl.summary as given, rulings 19 and 31.
    final book = Fixture().run([
      Fixture.units(TradeSide.buy, day('2026-10-01'), '10', '100', fee: 10000),
      Fixture.units(TradeSide.sell, day('2026-11-01'), '10', '150', fee: 2000),
    ]);
    LedgerView ledgerOf(OrbitData d) => LedgerView(
      groups: d.groups,
      accounts: d.accounts,
      categories: d.categories,
      txs: d.txs,
      recurring: d.recurring,
      currencies: d.currencies.isEmpty ? const [inr] : d.currencies,
      loaded: true,
    );
    LegsReady f8Legs(Book b) {
      final legs = InvestmentLegs.index(b.$1);
      return LegsReady({
        for (final role in [InvestmentLegRole.realisedGain, InvestmentLegRole.realisedLoss])
          for (final id in legs.byRole[role]!)
            id: role == InvestmentLegRole.realisedGain ? LeftOutKind.gain : LeftOutKind.loss,
        for (final role in [InvestmentLegRole.buyCharges, InvestmentLegRole.sellCharges])
          for (final id in legs.byRole[role]!) id: LeftOutKind.charges,
      });
    }

    MonthlyReview withBook(String month, Book b, {ReviewInvestmentSource? source}) => review(
      month,
      inputs(ledgerOf(b.$2), legs: f8Legs(b), investments: source ?? ReviewInvestmentReady(b.$1, b.$2, 0)),
    );

    test('4. booked profit/loss and charges are F8\'s; drill-downs are F8\'s entry ids', () {
      final november = ready(withBook('2026-11', book).investments);
      final pnl = ready(november.pnl);
      expect(pnl.recordedGrossPaise, 50000);
      expect(pnl.chargesBookedPaise, 2000);
      expect(pnl.sellChargesBookedPaise, 2000);
      expect(pnl.periodLedgerNetPaise, 48000);
      expect(november.chargeLines.map((l) => l.txId), [pnl.bookedCharges.single.txId]);
      // D9-A second number: the October buy charge belongs to this sale; shown apart, never in the net.
      expect(pnl.saleAllocatedChargesPaise, 12000);
      expect(pnl.periodLedgerNetPaise, pnl.recordedGrossPaise! - pnl.chargesBookedPaise);
      expect(november.pnlLines.map((l) => l.txId).toSet(), pnl.sales.single.pnlEntryIds);
    });

    test('4. a month boundary: the October buy charge is October\'s, with no sale and no result', () {
      final october = ready(ready(withBook('2026-10', book).investments).pnl);
      expect(october.sales, isEmpty);
      expect(october.buyChargesBookedPaise, 10000);
      expect(october.sellChargesBookedPaise, 0);
    });

    test('4. a sale with no recorded result keeps F8\'s null: no partial gross, no net', () {
      final b = units.converted(linked: false);
      final r = withBook('2025-02', b);
      final pnl = ready(ready(r.investments).pnl);
      expect(pnl.recordedGrossPaise, isNull);
      expect(pnl.periodLedgerNetPaise, isNull);
      expect(pnl.missingRecordedSaleCount, 1);
    });

    test('4. F8 unavailable shows unavailable with F8\'s reason and is listed in Needs attention', () {
      final broken = (
        book.$1,
        OrbitData(
          groups: book.$2.groups,
          accounts: book.$2.accounts,
          categories: book.$2.categories,
          txs: [...book.$2.txs, book.$2.txs.first],
          recurring: book.$2.recurring,
          currencies: book.$2.currencies,
        ),
      );
      final r = withBook('2026-11', book, source: ReviewInvestmentReady(broken.$1, broken.$2, 0));
      final inv = ready(r.investments);
      expect((inv.pnl as SectionUnavailable<InvestmentPnlReady>).reason, 'Investment records need attention');
      expect(inv.pnlLines, isEmpty);
      expect(inv.chargeLines, isEmpty);
      expect(r.attention.map((a) => a.kind), contains(AttentionKind.investmentsUnavailable));
    });

    test('4. IPO adjustment is its own row from F8\'s figure, never merged into write-offs', () {
      final f = ipo.IpoFixture()
        ..apply(1, 1200)
        ..allot('held', 2, '10', 1000)
        ..sale('sale', 3, '10', 1000, 150)
        ..adjust('difference', 4, 200);
      final b = f.book(closed: true);
      final view = ledgerOf(b.$2);
      final legs = ReviewSources.legsFromPersonal(
        PersonalReady(const [], 'INR', investmentLegs: InvestmentLegs.index(b.$1)),
        ledger: view,
      ) as LegsReady;
      expect(legs.byTxId['difference'], LeftOutKind.ipoAdjustment);
      final withF8 = ready(
        review('1970-01', inputs(view, legs: legs, investments: ReviewInvestmentReady(b.$1, b.$2, 0))).investments,
      );
      expect(withF8.ipoAdjustments!.minor, 200);
      expect(withF8.ipoAdjustments!.lines.single.txId, 'difference');
      expect(withF8.writeOffs, isNull);
      final noF8 = ready(review('1970-01', inputs(view, legs: legs)).investments);
      expect(noF8.ipoAdjustments!.minor, 200, reason: 'without F8 the left-out kind gives the same row');
      expect(noF8.writeOffs, isNull);
    });

    test('4. loading is unavailable without an attention item; no source hides the part', () {
      final loading = withBook('2026-11', book, source: const ReviewInvestmentLoading());
      expect(
        (ready(loading.investments).pnl as SectionUnavailable<InvestmentPnlReady>).reason,
        ReviewInvestmentModel.loading,
      );
      expect(loading.attention.map((a) => a.kind), isNot(contains(AttentionKind.investmentsUnavailable)));
      final unreadable = withBook(
        '2026-11',
        book,
        source: const ReviewInvestmentUnreadable(ReviewInvestmentModel.unreadable),
      );
      expect(unreadable.attention.map((a) => a.kind), contains(AttentionKind.investmentsUnavailable));
    });
  });

  group('shared money per app (PLAN 5.7 F5 row): F5 SharedMonthReport as given', () {
    SharedMonthLine line(SourceKind app, {int newIn = 0, int open = 0}) => SharedMonthLine(
      app: app,
      currency: 'INR',
      newToReceive: newIn,
      newToPay: 0,
      settledReceived: 0,
      settledPaid: 0,
      openToReceive: open,
      openToPay: 0,
    );
    final period = Period(LocalDate(2026, 10, 1), LocalDate(2026, 11, 1));

    test('F5\'s lines in F5\'s order; all-zero lines dropped; needs-review count is an attention item', () {
      final splitwise = line(SourceKind.splitwise, newIn: 50000, open: 50000),
          borrow = line(SourceKind.borrow, open: 1000);
      final r = review(
        '2026-10',
        inputs(
          ledger(october),
          sharedMonth: SectionReady(
            SharedMonthReady(period: period, lines: [splitwise, line(SourceKind.splitkaro), borrow], needsReview: 2),
          ),
        ),
      );
      expect(ready(r.shared), [splitwise, borrow]);
      final item = r.attention.singleWhere((a) => a.kind == AttentionKind.sharedReview);
      expect(item.count, 2);
      expect(item.message, '2 shared changes to review in People');
    });

    test('F5 unavailable is unavailable with F5\'s reason, never zero; not passed hides the section', () {
      final r = review(
        '2026-10',
        inputs(ledger(october), sharedMonth: const SectionUnavailable(SharedMonthReport.unavailable)),
      );
      expect((r.shared as SectionUnavailable<List<SharedMonthLine>>).reason, SharedMonthReport.unavailable);
      expect(r.attention.map((a) => a.kind), isNot(contains(AttentionKind.sharedReview)));
      expect(review('2026-10', inputs(ledger(october))).shared, isA<SectionHidden<List<SharedMonthLine>>>());
    });

    test('the needs-review item stays when personal spending is unavailable', () {
      final r = review(
        '2026-10',
        inputs(
          ledger(october),
          legs: const LegsUnavailable('Investments need attention.'),
          sharedMonth: SectionReady(SharedMonthReady(period: period, lines: const [], needsReview: 1)),
        ),
      );
      expect(r.attention.map((a) => a.kind), [AttentionKind.investmentsUnavailable, AttentionKind.sharedReview]);
      expect(r.attention.last.message, '1 shared change to review in People');
    });
  });

  test('5. an entry dated 28 Oct and saved 3 Nov is in October and in "added late"', () {
    final s = ledger([tx('late', TxType.expense, 245000, '2026-10-28', category: 'shop', created: '2026-11-03')]);
    final r = review('2026-10', inputs(s));
    expect(ready(r.summary).spending.minor, 245000);
    final late = ready(r.late);
    expect(late.lines.single.txId, 'late');
    expect(late.expense, 245000);
    expect(ready(review('2026-11', inputs(s)).late).lines, isEmpty);
  });

  group('6. since reviewed', () {
    ReviewNote marked(MonthlyReview r, LedgerView s) =>
        ReviewNote(month: '2026-10', reviewedAt: 99, fingerprint: MonthlyReviewEngine.fingerprint(r, s), updatedAt: 99);

    test('add, edit and delete after marking give the right changes', () {
      final s = ledger(october);
      final note = marked(review('2026-10', inputs(s)), s);
      expect(review('2026-10', inputs(s, reviewed: note)).sinceReviewed, isA<UnchangedSinceReview>());

      final changed = ledger(
        [
          ...october.where((t) => t.id != 'shop'),
          tx('fly', TxType.expense, 800000, '2026-10-20', category: 'travel'),
          tx('extra', TxType.expense, 10000, '2026-10-25', category: 'food'),
        ].where((t) => t != october[4]).toList(),
      );
      final since = review('2026-10', inputs(changed, reviewed: note)).sinceReviewed as ChangedSinceReview;
      final fields = {for (final c in since.changes) c.label ?? c.field.name: (c.before, c.after)};
      expect(fields['spending'], (945000, 945000 - 40000 + 20000 + 10000));
      expect(fields['Shopping'], (40000, 0));
      expect(fields['Travel'], (780000, 800000));
      expect(fields['Food & dining'], (110000, 120000));
      expect(fields.containsKey('entryCount'), isFalse);
    });

    test('a changed month-start day reports moved boundaries instead of lines', () {
      final s = ledger(october);
      final note = marked(review('2026-10', inputs(s)), s);
      final moved = ledger(october, settings: const Settings(monthStartDay: 5));
      expect(review('2026-10', inputs(moved, reviewed: note)).sinceReviewed, isA<BoundariesChanged>());
    });

    test('the fingerprint survives encode and decode', () {
      final s = ledger(october);
      final f = MonthlyReviewEngine.fingerprint(review('2026-10', inputs(s)), s)!;
      expect(ReviewFingerprint.decode(f.encode()), f);
      expect(() => ReviewFingerprint.decode('{"v":2}'), throwsFormatException);
      expect(() => ReviewFingerprint.decode('nope'), throwsFormatException);
    });
  });

  test('categories, payees and what changed', () {
    final r = review('2026-10', inputs(ledger([...october, ...september])));
    final cats = ready(r.categories);
    expect(cats.first.label, 'Travel');
    final food = cats.firstWhere((c) => c.key == 'food');
    expect((food.current, food.previous), (110000, 50000));
    final payees = ready(r.payees);
    final swiggy = payees.firstWhere((p) => p.key == 'swiggy');
    expect((swiggy.label, swiggy.current, swiggy.lines.length), ('Swiggy', 60000, 2));
    final changes = ready(r.changes);
    expect(changes.map((c) => (c.label, c.kind)).toList(), [
      ('Travel', ChangeKind.added),
      ('Shopping', ChangeKind.down),
      ('Food & dining', ChangeKind.up),
    ]);
    expect(changes[2].payee, 'Swiggy');
    expect(ready(r.payees).length, lessThanOrEqualTo(MonthlyReviewEngine.topPayees));
    expect(r.attention.single.kind, AttentionKind.noCategory);
    expect(r.attention.single.amount, 15000);
  });

  test('9. a missing currency rate makes money sections Unavailable, never partial', () {
    const usdNoRate = Currency(code: 'USD', name: 'Dollar', symbol: r'$', rate: 0, main: false);
    final s = ledger(
      [
        ...october,
        tx('abroad', TxType.expense, 1000, '2026-10-05', account: 'usd', category: 'travel'),
      ],
      currencies: const [inr, usdNoRate],
    );
    final r = review('2026-10', inputs(s));
    expect(r.summary, isA<SectionUnavailable<ReviewSummary>>());
    expect(r.budgets, isA<SectionUnavailable<List<BudgetRow>>>());
    expect(r.attention.single.kind, AttentionKind.personalUnavailable);
    expect(r.goals, isA<SectionReady<List<GoalRow>>>());
  });

  test('10. overflow reports the supported range instead of wrapping', () {
    final s = ledger([
      tx('a', TxType.expense, 9000000000000000000, '2026-10-05', category: 'shop'),
      tx('b', TxType.expense, 9000000000000000000, '2026-10-06', category: 'shop'),
    ]);
    final r = review('2026-10', inputs(s));
    final summary = r.summary;
    expect(summary, isA<SectionUnavailable<ReviewSummary>>());
    expect(
      (summary as SectionUnavailable).reason,
      anyOf(MonthlyReviewEngine.overflowMessage, contains('Personal spending')),
    );
  });

  test('11. budget rows are F3 summaries for the month, on each budget basis', () {
    final s = ledger(
      october,
      budgets: const [
        Budget(id: 'b-food', categoryId: 'food', amount: 80000, sortOrder: 0),
        Budget(id: 'b-all', categoryId: null, amount: 500000, sortOrder: 1),
      ],
    );
    // Legacy budgets (no plan) count on the Ledger basis, as F3 rules; a new plan counts your share.
    for (final records in [
      BudgetRecords.empty,
      const BudgetRecords(
        plans: {
          'b-food': BudgetPlan.forNewBudget('b-food'),
          'b-all': BudgetPlan.forNewBudget('b-all'),
        },
      ),
    ]) {
      final rows = ready(review('2026-10', inputs(s, budgetRecords: records)).budgets);
      final food = rows.firstWhere((b) => b.id == 'b-food/202610');
      expect((food.label, food.limit, food.used, food.over, food.left), ('Food & dining', 80000, 110000, true, -30000));
      expect(food.lines.fold<int>(0, (a, l) => a + l.expense), food.used);
      expect(rows.firstWhere((b) => b.id == 'b-all/202610').used, 945000);
    }
  });

  group('goals come only from F6 GoalSummaries.period', () {
    const goa = Goal(
      id: 'goa',
      name: 'Goa trip',
      kind: Goal.planned,
      currency: 'INR',
      targetMinor: 2500000,
      dueDate: '2026-12-16',
      nextContributionDate: '2026-11-16',
      createdAt: 1,
      updatedAt: 1,
    );
    const save = Account(
      id: 'save',
      name: 'Synthetic savings',
      groupId: 'g',
      currency: 'INR',
      hidden: false,
      sortOrder: 0,
    );
    GoalEvent ev(String id, String kind, int delta, String date) => GoalEvent(
      id: id,
      goalId: 'goa',
      accountId: 'save',
      cycle: 1,
      kind: kind,
      deltaMinor: delta,
      timestamp: day(date),
      snapshotJson: jsonEncode({'id': 'goa', 'currency': 'INR', 'kind': Goal.planned, 'cycle': 1}),
    );
    final trip = Tx(
      id: 'trip',
      type: TxType.expense,
      date: day('2026-10-20'),
      accountId: 'save',
      amount: 200000,
      createdAt: 1,
      updatedAt: 1,
    );
    GoalsSnapshot snapshot({List<GoalEvent>? events}) => GoalsSnapshot(
      loaded: true,
      goals: const [goa],
      allocations: const [GoalAllocation(goalId: 'goa', accountId: 'save', amountMinor: 1700000)],
      events:
          events ??
          [
            ev('e1', 'reserve', 1300000, '2026-09-02'),
            ev('e2', 'reserve', 500000, '2026-10-02'),
            ev('e3', 'release', -100000, '2026-10-15'),
            ev('e4', 'reserve', 900000, '2026-11-02'),
          ],
      links: [
        GoalLink(
          id: 'l1',
          goalId: 'goa',
          txId: 'trip',
          amountMinor: 200000,
          role: GoalLink.purchase,
          cycle: 1,
          createdAt: day('2026-10-20'),
          updatedAt: day('2026-10-20'),
        ),
      ],
      entries: [trip],
      accounts: const [save],
      groups: const [AccountGroup(id: 'g', name: 'Bank', kind: GroupKind.bank, sortOrder: 0)],
      balances: const {'save': 5000000},
    );
    final asOf = LocalDate(2026, 11, 16);

    test('a past month: F6 totals, used from goal, and F6 reason for past progress', () {
      final g = snapshot();
      final row = ready(review('2026-10', inputs(ledger(october), goals: g, asOf: asOf)).goals).single;
      final f6 = (GoalSummaries.period(
        g,
        LocalDate(2026, 10, 1),
        LocalDate(2026, 10, 31),
        asOf: asOf,
      ) as GoalsReady<GoalPeriodOverview>).value.goals.single;
      expect(
        (row.setAside, row.used, row.released, row.refunded, row.rereserved),
        (f6.totals.contributed, f6.totals.used, f6.totals.released, f6.totals.refunded, f6.totals.rereserved),
      );
      expect((row.setAside, row.used, row.released), (500000, 200000, 100000));
      expect(row.through, LocalDate(2026, 10, 31));
      expect(row.reservedNow, isNull);
      expect(row.progressNote, (f6.progressAtEnd as GoalsUnavailable<GoalSummary>).reason);
    });

    test('the current month is covered up to today, with F6 current progress', () {
      final g = snapshot();
      final row = ready(review('2026-11', inputs(ledger(october), goals: g, asOf: asOf)).goals).single;
      final now = (GoalSummaries.current(g, asOf) as GoalsReady<GoalsOverview>).value.goals.single;
      expect(row.through, asOf);
      expect((row.setAside, row.used), (900000, 0));
      expect(row.reservedNow, now.totalReserved);
      expect(row.progressNote, isNull);
    });

    test('F6 unavailable stays unavailable: future month, damaged history, loading', () {
      final future = review('2026-12', inputs(ledger(october), goals: snapshot(), asOf: asOf)).goals;
      expect(future, isA<SectionUnavailable<List<GoalRow>>>());
      final bad = review(
        '2026-10',
        inputs(
          ledger(october),
          goals: snapshot(events: [ev('x', 'reserve', -5, '2026-10-02')]),
          asOf: asOf,
        ),
      ).goals;
      expect((bad as SectionUnavailable).reason, GoalSummaries.unavailable);
      expect(
        review('2026-10', inputs(ledger(october), goals: const GoalsSnapshot(), asOf: asOf)).goals,
        isA<SectionUnavailable<List<GoalRow>>>(),
      );
    });
  });

  group('practice comes only from F2 PaperSummary.forPeriod', () {
    int at(int d, [int h = 10]) => DateTime(2026, 10, d, h).millisecondsSinceEpoch;
    final tcs = Contract.equity('TCS');
    final infy = Contract.equity('INFY');
    PaperPortfolio portfolio(String id, String name, {bool archived = false}) => PaperPortfolio(
      id: id,
      name: name,
      kind: PaperPortfolioKind.investing,
      startingCashPaise: 10000000,
      defaultMarginPercent: ExactDecimal.parse('20'),
      createdAt: at(1, 9),
      archived: archived,
    );
    PaperOrderRecord order(String id, Contract c, Side side, String qty, String price, int time, int charges) =>
        PaperOrderRecord(
          portfolioId: 'p1',
          fill: Fill(
            id: id,
            contract: c,
            product: Product.carry,
            side: side,
            at: time,
            quantity: ExactDecimal.parse(qty),
            price: ExactDecimal.parse(price),
            charges: Charges(charges),
          ),
        );
    final snapshot = PaperCodec.build([
      portfolio('p1', 'Swing practice'),
      order('o1', tcs, Side.buy, '10', '4000', at(3), 100),
      order('o2', tcs, Side.sell, '10', '4100', at(12), 120),
      order('o3', infy, Side.buy, '5', '1500', at(14), 50),
      portfolio('p0', 'Archived', archived: true),
    ]);

    test('rows are F2 rows; never in spending; archived hidden; missing price stays unavailable', () {
      final plain = review('2026-10', inputs(ledger(october)));
      expect(plain.practice, isA<SectionHidden<List<PaperPeriodItem>>>());
      final base = inputs(ledger(october));
      final r = review(
        '2026-10',
        ReviewInputs(
          ledger: base.ledger,
          personal: base.personal,
          legs: base.legs,
          goals: base.goals,
          budgets: base.budgets,
          asOf: base.asOf,
          paper: PaperState(loaded: true, snapshot: snapshot),
        ),
      );
      final items = ready(r.practice);
      final f2 = PaperSummary.forPeriod(snapshot, LocalDate(2026, 10, 1), LocalDate(2026, 10, 31));
      expect(items.map((i) => i.id), f2.map((i) => i.id));
      expect(items.map((i) => i.id), ['p1']);
      final row = items.single as PaperPeriodRow, want = f2.single as PaperPeriodRow;
      expect(
        (row.netRealisedPaise, row.chargesPaise, row.tradeCount, row.cashPaise, row.unrealisedPaise),
        (want.netRealisedPaise, want.chargesPaise, want.tradeCount, want.cashPaise, null),
      );
      expect(ready(r.summary).spending.minor, ready(plain.summary).spending.minor);
    });

    test('unreadable practice data is unavailable; no portfolio hides the section', () {
      ReviewInputs withPaper(PaperState p) {
        final base = inputs(ledger(october));
        return ReviewInputs(
          ledger: base.ledger,
          personal: base.personal,
          legs: base.legs,
          goals: base.goals,
          budgets: base.budgets,
          asOf: base.asOf,
          paper: p,
        );
      }

      expect(
        (review(
                  '2026-10',
                  withPaper(const PaperState(loaded: true, error: 'Practice data could not be read.')),
                ).practice
                as SectionUnavailable)
            .reason,
        'Practice data could not be read.',
      );
      expect(
        review('2026-10', withPaper(const PaperState())).practice,
        isA<SectionUnavailable<List<PaperPeriodItem>>>(),
      );
      expect(
        review('2026-10', withPaper(PaperState(loaded: true, snapshot: PaperSnapshot.empty))).practice,
        isA<SectionHidden<List<PaperPeriodItem>>>(),
      );
    });
  });

  test('default month: first 10 days open the previous month (D8)', () {
    final s = ledger(const []);
    expect(MonthlyReviewEngine.defaultMonth(LocalDate(2026, 11, 3), s), YearMonth(2026, 10));
    expect(MonthlyReviewEngine.defaultMonth(LocalDate(2026, 11, 10), s), YearMonth(2026, 10));
    expect(MonthlyReviewEngine.defaultMonth(LocalDate(2026, 11, 11), s), YearMonth(2026, 11));
  });

  test('canonical report adapter distinguishes loading, empty, trading and unavailable', () {
    expect(ReviewSources.legsFromPersonal(const PersonalLoading(), ledger: ledger([])), isA<LegsLoading>());
    final empty = PersonalReady(
      const [],
      'INR',
      investmentLegs: InvestmentLegs.index(const InvestmentSnapshot()),
      tradingTxIds: const {'trade-leg'},
    );
    expect((ReviewSources.legsFromPersonal(empty, ledger: ledger([])) as LegsReady).byTxId, {
      'trade-leg': LeftOutKind.trading,
    });
    expect(ReviewSources.legsFromPersonal(const PersonalReady([], 'INR'), ledger: ledger([])), isA<LegsUnavailable>());
    expect(
      ReviewSources.legsFromPersonal(const PersonalUnavailable('Damaged'), ledger: ledger([])),
      isA<LegsUnavailable>(),
    );
  });

  test('budgets come from F3: loading holds the review, unreadable settings only the section', () {
    final s = ledger(
      october,
      budgets: const [Budget(id: 'b-food', categoryId: 'food', amount: 80000, sortOrder: 0)],
    );
    expect(MonthlyReviewEngine.build(YearMonth(2026, 10), inputs(s, budgetRecords: null)), isA<ReviewLoading>());
    final base = inputs(s);
    final personal = base.personal;
    final broken = ReviewInputs(
      ledger: s,
      personal: personal,
      legs: base.legs,
      goals: base.goals,
      asOf: base.asOf,
      budgets: ReviewSources.budgetsFrom(ledger: s, personal: personal, records: null, recordsError: 'bad'),
    );
    final r = review('2026-10', broken);
    expect((r.budgets as SectionUnavailable).reason, 'Budget settings could not be read.');
    expect(r.summary, isA<SectionReady<ReviewSummary>>());
  });

  test('a weekly budget gives one row per week overlapping the month, labelled with its dates', () {
    final s = ledger(
      october,
      budgets: const [Budget(id: 'b-food', categoryId: 'food', amount: 80000, sortOrder: 0)],
    );
    final rows = ready(
      review(
        '2026-10',
        inputs(
          s,
          budgetRecords: const BudgetRecords(
            plans: {
              'b-food': BudgetPlan(budgetId: 'b-food', kind: BudgetPeriodKind.weekly),
            },
          ),
        ),
      ).budgets,
    );
    expect(rows.length, greaterThan(4));
    expect(rows.every((r) => r.label.startsWith('Food & dining (')), isTrue);
    expect(rows.map((r) => r.id).toSet().length, rows.length);
    expect(rows.fold<int>(0, (a, r) => a + r.lines.length), greaterThan(0));
  });
}
