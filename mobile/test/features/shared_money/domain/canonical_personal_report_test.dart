import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/core/preferences/settings.dart';
import 'package:orbit/core/utils/dates.dart';
import 'package:orbit/features/investments/data/investment_legs.dart';
import 'package:orbit/features/investments/domain/investment_ledger.dart';
import 'package:orbit/features/investments/domain/investment_model.dart';
import 'package:orbit/features/review/data/monthly_review_engine.dart';
import 'package:orbit/features/review/data/review_sources.dart';
import 'package:orbit/features/review/domain/monthly_review.dart';
import 'package:orbit/features/shared_money/domain/personal_report.dart';
import 'package:orbit/features/shared_money/domain/personal_report_inputs.dart';
import 'package:orbit/features/shared_money/domain/shared_engine.dart';
import 'package:orbit/features/shared_money/domain/shared_model.dart';
import 'package:orbit/features/shared_money/domain/shared_read_model.dart';
import 'package:orbit/features/shared_money/domain/sources/sources_model.dart';
import 'package:orbit/features/shared_money/domain/sources/sources_read_model.dart';
import 'package:orbit/features/trading/domain/trading_model.dart';
import 'package:orbit/shared/ledger/domain/ledger_view.dart';
import 'package:orbit/shared/ledger/domain/models.dart';
import 'package:orbit/shared/ledger/domain/periods.dart';

import '../../../support/ledger_fixture.dart';
import '../../investments/fixture.dart';

LedgerView reportView(OrbitData d, {Settings settings = const Settings()}) => LedgerView(
  groups: d.groups,
  accounts: d.accounts,
  categories: d.categories,
  txs: d.txs,
  currencies: d.currencies,
  recurring: d.recurring,
  budgets: d.budgets,
  bookmarks: d.bookmarks,
  tags: d.tags,
  memos: d.memos,
  settings: settings,
  loaded: true,
);

PersonalReport canonical(
  OrbitData d, {
  SharedSnapshot shared = const SharedSnapshot(),
  SourcesSnapshot sources = SourcesSnapshot.empty,
  InvestmentSnapshot investments = const InvestmentSnapshot(),
  TradingSnapshot? trading,
  Settings settings = const Settings(),
  int generation = 0,
  SourcesLoadState? sourceState,
  InvestmentLegsState? investmentState,
  TradingOwnedState? tradingState,
}) => SharedReports.personal(
  reportView(d, settings: settings),
  SharedReady(shared, generation, const {}, d),
  sources: sourceState ?? SourcesReady(sources, d, generation),
  legs: investmentState ?? PersonalInvestmentsReady(investments, d, generation),
  trading: tradingState ?? TradingOwnedReady(trading ?? TradingSnapshot.empty, d, generation),
  generation: generation,
);

void main() {
  test('all owners must be explicitly ready; omitted owners never mean empty', () {
    final d = Fx.ledger();
    expect(
      SharedReports.personal(reportView(d), SharedReady(const SharedSnapshot(), 0, const {}, d)),
      isA<PersonalLoading>(),
    );
    for (final state in [
      canonical(d, sourceState: const SourcesLoading()),
      canonical(d, investmentState: const InvestmentLegsLoading()),
      canonical(d, tradingState: const TradingOwnedLoading()),
    ]) {
      expect(state, isA<PersonalLoading>());
    }
    for (final state in [
      canonical(d, sourceState: const SourcesUnavailable('bad')),
      canonical(d, investmentState: const InvestmentLegsUnavailable('bad')),
      canonical(d, tradingState: const TradingOwnedUnavailable('bad')),
      canonical(d, investmentState: InvestmentLegsReady(InvestmentLegs.empty)),
    ]) {
      expect(state, isA<PersonalUnavailable>());
    }
  });

  test('owner generations, financial snapshots and budget context cannot be mixed', () {
    final d = Fx.ledger();
    expect(canonical(d, sourceState: SourcesReady(SourcesSnapshot.empty, d, 1)), isA<PersonalUnavailable>());
    expect(
      canonical(d, investmentState: PersonalInvestmentsReady(const InvestmentSnapshot(), d.copyWith(txs: []), 0)),
      isA<PersonalUnavailable>(),
    );
    expect(
      canonical(
        d,
        tradingState: TradingOwnedReady(
          TradingSnapshot.empty,
          d.copyWith(budgets: const [Budget(id: 'b', categoryId: null, amount: 100, sortOrder: 0)]),
          0,
        ),
      ),
      isA<PersonalUnavailable>(),
    );
  });

  test('exact F8 saved-leg exclusions; ordinary lookalikes remain counted; missing owned leg refuses', () {
    final f = Fixture();
    final (snapshot, data) = f.run([
      Fixture.units(TradeSide.buy, 1, '10', '100', fee: 2000),
      Fixture.units(TradeSide.sell, 2, '4', '150', fee: 1000),
      Fixture.units(TradeSide.sell, 3, '6', '50', fee: 500),
    ]);
    final d = data.copyWith(
      txs: [
        ...data.txs,
        Fx.tx('ordinary', amount: 2000, account: 'wallet', category: 'fees').copyWith(note: 'Trading profit'),
      ],
    );
    final r = canonical(d, investments: snapshot) as PersonalReady;
    expect(r.excludedTxIds, InvestmentLegs.index(snapshot).outOfIncomeAndSpending);
    expect(r.entries.any((e) => r.excludedTxIds.contains(e.sourceTxId)), isFalse);
    expect(SharedReports.sums(r.entries).expense, 2000);
    expect(SharedReports.sums(r.entries).income, 0);
    final view = r.ledger!;
    final ownerKinds = ReviewSources.legsFromPersonal(r, ledger: view);
    final result = MonthlyReviewEngine.build(
      YearMonth(1970, 1),
      ReviewInputs(
        ledger: view,
        personal: r,
        legs: ownerKinds,
        goals: null,
        budgets: const BudgetsUnavailable('Not under test.'),
        asOf: LocalDate(2026, 11, 16),
      ),
    ) as ReviewBuilt;
    final separate = (result.review.investments as SectionReady<InvestmentsSummary>).value;
    expect({
      for (final amount in separate.byKind.values)
        for (final line in amount.lines) line.txId,
    }, r.excludedTxIds);
    final gone = r.excludedTxIds.first;
    expect(
      canonical(d.copyWith(txs: d.txs.where((t) => t.id != gone).toList()), investments: snapshot),
      isA<PersonalUnavailable>(),
    );
  });

  test('PF contribution stays income; overlapping shared ownership is refused even though it is not excluded', () {
    const platform = Platform(
      id: 'pf',
      name: 'PF',
      fundingAccountId: null,
      stocksAccountId: null,
      otherAccountId: 'pfacc',
    );
    const instrument = Instrument(
      id: 'pf',
      platformId: 'pf',
      name: 'PF',
      kind: AssetKind.other,
      mode: HoldingMode.amount,
    );
    final base = Fx.ledger(txs: []).copyWith(accounts: [...Fx.ledger().accounts, Fixture.account('pfacc')]);
    const before = InvestmentSnapshot(platforms: [platform], instruments: [instrument]);
    final plan = InvestmentLedger.planTrade(
      before,
      base,
      TradeDraft(instrumentId: 'pf', side: TradeSide.buy, at: Fx.now, amountPaise: 200000),
      () => 'contribution',
      Fx.now,
    ) as PlanOk;
    final d = base.copyWith(txs: plan.upsertTxs);
    final r = canonical(d, investments: plan.snapshot) as PersonalReady;
    expect(SharedReports.sums(r.entries).income, 200000);
    expect(r.excludedTxIds, isEmpty);
    final shared = SharedSnapshot(
      parties: const [SharedParty(id: 'p', name: 'P', kind: PartyKind.organisation)],
      items: [
        SharedItem(
          id: 'i',
          title: 'Claim',
          kind: SharedKind.claim,
          sourceTxId: 'claim-expense',
          categoryId: 'food',
          date: Fx.now - 1,
          currency: 'INR',
          total: 200000,
          ownShare: 0,
        ),
      ],
      debts: const [
        SharedDebt(id: 'd', itemId: 'i', partyId: 'p', direction: DebtDirection.receive, principal: 200000),
      ],
      adjustments: [
        SharedAdjustment(id: 'a', debtId: 'd', date: Fx.now - 1, kind: AdjustmentKind.recognise, amount: 200000),
      ],
      settlements: [
        SharedSettlement(
          id: 's',
          txId: 'contribution',
          partyId: 'p',
          direction: DebtDirection.receive,
          currency: 'INR',
          date: Fx.now,
        ),
      ],
      applications: const [SharedApplication(id: 'link', settlementId: 's', debtId: 'd', amount: 200000)],
    );
    final coowned = d.copyWith(
      txs: [
        ...d.txs,
        Fx.tx('claim-expense', amount: 200000).copyWith(date: Fx.now - 1),
      ],
    );
    SharedEngine.validate(shared, coowned.txs, coowned.accounts);
    expect(
      (canonical(coowned, investments: plan.snapshot, shared: shared) as PersonalUnavailable).message,
      contains('conflicting owners'),
    );
  });

  test('createdAt and addedLate use the row period including custom month starts', () {
    final day = LocalDate(2026, 10, 5).startOfDayEpochMs;
    const settings = Settings(monthStartDay: 10);
    final end = monthPeriod(monthOf(LocalDate.fromEpochMs(day), settings), settings).endEpoch;
    final d = Fx.ledger(
      txs: [
        Fx.tx('on-time').copyWith(date: day, createdAt: end - 1),
        Fx.tx('late').copyWith(date: day, createdAt: end),
      ],
    );
    final rows = (canonical(d, settings: settings) as PersonalReady).entries;
    expect(rows.singleWhere((e) => e.sourceTxId == 'on-time').addedLate, isFalse);
    expect(rows.singleWhere((e) => e.sourceTxId == 'late').addedLate, isTrue);
    expect(rows.singleWhere((e) => e.sourceTxId == 'late').createdAt, end);
    expect(rows.every((e) => e.source == null && e.originalDate == null), isTrue);
  });

  test('legacy virtual own share has explicit unknown creation metadata and unchanged amount', () {
    final shared = SharedSnapshot(
      parties: const [SharedParty(id: 'p', name: 'P', kind: PartyKind.person)],
      items: [
        SharedItem(
          id: 'i',
          title: 'Dinner',
          kind: SharedKind.bill,
          payerPartyId: 'p',
          date: Fx.now,
          currency: 'INR',
          total: 300000,
          ownShare: 100000,
        ),
      ],
      debts: const [SharedDebt(id: 'd', itemId: 'i', partyId: 'p', direction: DebtDirection.pay, principal: 100000)],
    );
    final row = (canonical(Fx.ledger(txs: []), shared: shared) as PersonalReady).entries.single;
    expect((row.flow.expense, row.source, row.createdAt, row.addedLate), (100000, 'orbit', null, null));
  });
}
