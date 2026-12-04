import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/features/investments/data/investment_legs.dart';
import 'package:orbit/features/investments/domain/investment_model.dart';
import 'package:orbit/features/investments/domain/posting.dart';
import 'package:orbit/features/review/data/review_sources.dart';
import 'package:orbit/features/review/domain/monthly_review.dart';
import 'package:orbit/features/shared_money/domain/personal_report.dart';
import 'package:orbit/shared/ledger/domain/models.dart';

import '../review_test_fixtures.dart';

Trade trade(String id) => Trade(
  id: id,
  instrumentId: 'synthetic',
  side: TradeSide.buy,
  at: day('2026-10-15'),
  seq: 0,
  quantity: null,
  price: null,
  grossPaise: 100,
  chargesPaise: 10,
  cashAccountId: 'bank',
  legs: const [
    LegLink(PostingRole.realisedGain, 'gain'),
    LegLink(PostingRole.realisedLoss, 'loss'),
    LegLink(PostingRole.buyCharges, 'buy-fee'),
    LegLink(PostingRole.sellCharges, 'sell-fee'),
    LegLink(PostingRole.writeOff, 'write-off'),
    LegLink(PostingRole.contribution, 'contribution'),
    LegLink(PostingRole.purchase, 'purchase'),
  ],
);

void main() {
  final snapshot = InvestmentSnapshot(
    trades: [trade('one'), trade('two')],
    ipos: [
      const IpoApplication(
        id: 'ipo',
        instrumentId: 'synthetic',
        fundingAccountId: 'bank',
        events: [
          IpoEvent(
            id: 'sell-gain',
            kind: IpoEventKind.sell,
            at: 1,
            seq: 0,
            amountPaise: 100,
            txId: 'sale',
            pnlTxId: 'ipo-gain',
          ),
          IpoEvent(
            id: 'sell-loss',
            kind: IpoEventKind.sell,
            at: 1,
            seq: 1,
            amountPaise: 100,
            txId: 'sale-two',
            pnlTxId: 'ipo-loss',
          ),
          IpoEvent(
            id: 'adjust',
            kind: IpoEventKind.adjust,
            at: 1,
            seq: 2,
            amountPaise: 100,
            txId: 'ipo-adjust',
          ),
        ],
      ),
    ],
  );
  final s = ledger([
    for (final id in ['gain', 'ipo-gain', 'contribution']) tx(id, TxType.income, 100, '2026-10-15'),
    for (final id in [
      'loss',
      'ipo-loss',
      'buy-fee',
      'sell-fee',
      'write-off',
      'ipo-adjust',
    ])
      tx(id, TxType.expense, 10, '2026-10-15'),
  ]);
  test('uses exactly F8 exclusion set, deduplicates shared legs and labels IPO loss/adjustment', () {
    final legs = ReviewSources.legsFromPersonal(
      PersonalReady(const [], 'INR', investmentLegs: InvestmentLegs.index(snapshot)),
      ledger: s,
    ) as LegsReady;
    expect(
      legs.byTxId.keys.toSet(),
      InvestmentLegs.index(snapshot).outOfIncomeAndSpending,
    );
    expect(legs.byTxId, {
      'gain': LeftOutKind.gain,
      'loss': LeftOutKind.loss,
      'buy-fee': LeftOutKind.charges,
      'sell-fee': LeftOutKind.charges,
      'write-off': LeftOutKind.writeOff,
      'ipo-gain': LeftOutKind.gain,
      'ipo-loss': LeftOutKind.loss,
      'ipo-adjust': LeftOutKind.ipoAdjustment,
    });
    final r = review('2026-10', inputs(s, legs: legs));
    expect(
      ready(r.summary).income.minor,
      100,
      reason: 'contribution stays income',
    );
    expect(ready(r.summary).spending.minor, 0);
    expect(ready(r.investments).byKind[LeftOutKind.writeOff]!.minor, 10);
    expect(ready(r.investments).byKind[LeftOutKind.ipoAdjustment]!.minor, 10, reason: 'never merged into write-offs');
    expect(ready(r.investments).writeOffs!.lines.single.txId, 'write-off');
    expect(ready(r.investments).ipoAdjustments!.lines.single.txId, 'ipo-adjust');
    expect(ready(r.investments).byKind[LeftOutKind.charges]!.lines.length, 2);
  });
  test(
    'missing IPO profit/loss entry cannot be silently classified as a gain',
    () {
      expect(
        ReviewSources.legsFromPersonal(
          PersonalReady(const [], 'INR', investmentLegs: InvestmentLegs.index(snapshot)),
          ledger: ledger([]),
        ),
        isA<LegsUnavailable>(),
      );
    },
  );
}
