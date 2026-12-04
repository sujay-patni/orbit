// InvestmentLegs: entry ids by role and the one "left out of income and spending" set. Synthetic data.
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/features/investments/data/investment_legs.dart';
import 'package:orbit/features/investments/data/investment_repository.dart';
import 'package:orbit/features/investments/domain/investment_model.dart';
import 'package:orbit/features/investments/domain/posting.dart';
import 'package:orbit/shared/ledger/domain/models.dart';

import '../fixture.dart';

Trade _trade(
  String id,
  TradeSide side,
  List<LegLink> legs, {
  bool trashed = false,
  TradeOrigin origin = TradeOrigin.manual,
}) => Trade(
  id: id,
  instrumentId: 'x',
  side: side,
  at: 1,
  seq: 0,
  quantity: null,
  price: null,
  grossPaise: 100,
  chargesPaise: 0,
  cashAccountId: 'wallet',
  origin: origin,
  trashed: trashed,
  legs: legs,
);

void main() {
  test('planned buy and sell: profit, loss and charges are out; purchase and sale money are not', () {
    final f = Fixture();
    final (snap, data) = f.run([
      Fixture.units(TradeSide.buy, 1, '10', '100', fee: 2000),
      Fixture.units(TradeSide.sell, 2, '4', '150', fee: 1000), // profit
      Fixture.units(TradeSide.sell, 3, '6', '50', fee: 500), // loss
    ]);
    final legs = InvestmentLegs.index(snap);
    final txById = {for (final t in data.txs) t.id: t};

    // Every recorded trade entry is owned, with the role it was posted with.
    for (final t in snap.trades) {
      for (final l in t.legs) {
        expect(
          legs.ownersOf(l.txId),
          contains(
            LegOwner(
              txId: l.txId,
              role: InvestmentLegRole.ofPosting(l.role),
              tradeId: t.id,
            ),
          ),
        );
      }
    }
    expect(legs.byRole[InvestmentLegRole.realisedGain], hasLength(1));
    expect(legs.byRole[InvestmentLegRole.realisedLoss], hasLength(1));
    expect(legs.byRole[InvestmentLegRole.buyCharges], hasLength(1));
    expect(legs.byRole[InvestmentLegRole.sellCharges], hasLength(2));

    // The out set is exactly the income / expense entries of these trades; transfers are never in it.
    final incomeOrExpense = {
      for (final t in snap.trades)
        for (final l in t.legs)
          if (txById[l.txId]!.type != TxType.transfer) l.txId,
    };
    expect(legs.outOfIncomeAndSpending, incomeOrExpense);
    expect(legs.outOfIncomeAndSpending, hasLength(5));
    for (final id in legs.byRole[InvestmentLegRole.purchase]!.followedBy(
      legs.byRole[InvestmentLegRole.sale]!,
    )) {
      expect(legs.outOfIncomeAndSpending, isNot(contains(id)));
      expect(legs.owns(id), isTrue);
    }
  });

  test('contribution stays income; write-off is out', () {
    final s = InvestmentSnapshot(
      trades: [
        _trade('c', TradeSide.buy, const [
          LegLink(PostingRole.contribution, 'tx-contrib'),
        ]),
        _trade('w', TradeSide.sell, const [
          LegLink(PostingRole.writeOff, 'tx-writeoff'),
        ], origin: TradeOrigin.converted),
      ],
    );
    final legs = InvestmentLegs.index(s);
    expect(legs.outOfIncomeAndSpending, {'tx-writeoff'});
    expect(legs.byRole[InvestmentLegRole.contribution], {'tx-contrib'});
    expect(legs.owns('tx-contrib'), isTrue);
  });

  test('trashed trades are skipped', () {
    final s = InvestmentSnapshot(
      trades: [
        _trade('t', TradeSide.sell, const [
          LegLink(PostingRole.sale, 'tx-sale'),
          LegLink(PostingRole.realisedGain, 'tx-gain'),
        ], trashed: true),
      ],
    );
    final legs = InvestmentLegs.index(s);
    expect(legs.txIds, isEmpty);
    expect(legs.outOfIncomeAndSpending, isEmpty);
  });

  test('one entry backing several converted trades: one id, one owner per trade with its allocated part', () {
    final s = InvestmentSnapshot(
      trades: [
        _trade('a', TradeSide.sell, const [
          LegLink(PostingRole.sale, 'tx-sale', 600),
          LegLink(PostingRole.realisedGain, 'tx-gain', 60),
        ], origin: TradeOrigin.converted),
        _trade('b', TradeSide.sell, const [
          LegLink(PostingRole.sale, 'tx-sale', 400),
          LegLink(PostingRole.realisedGain, 'tx-gain', 40),
        ], origin: TradeOrigin.converted),
      ],
    );
    final legs = InvestmentLegs.index(s);
    expect(legs.ownersOf('tx-gain'), [
      const LegOwner(
        txId: 'tx-gain',
        role: InvestmentLegRole.realisedGain,
        tradeId: 'a',
        allocatedPaise: 60,
      ),
      const LegOwner(
        txId: 'tx-gain',
        role: InvestmentLegRole.realisedGain,
        tradeId: 'b',
        allocatedPaise: 40,
      ),
    ]);
    expect(legs.byRole[InvestmentLegRole.realisedGain], {'tx-gain'});
    expect(legs.outOfIncomeAndSpending, {'tx-gain'});
  });

  test('IPO: profit / loss and adjustment entries are out; block, refund and sale money are not; allotment comes from its trade', () {
    const s = InvestmentSnapshot(
      trades: [
        Trade(
          id: 'allot-trade',
          instrumentId: 'x',
          side: TradeSide.buy,
          at: 2,
          seq: 0,
          quantity: '5',
          price: '100',
          grossPaise: 50000,
          chargesPaise: 0,
          cashAccountId: 'ipo',
          origin: TradeOrigin.ipo,
          ipoId: 'ipo1',
          legs: [LegLink(PostingRole.purchase, 'tx-allot')],
        ),
      ],
      ipos: [
        IpoApplication(
          id: 'ipo1',
          instrumentId: 'x',
          fundingAccountId: 'bank',
          events: [
            IpoEvent(
              id: 'e1',
              kind: IpoEventKind.apply,
              at: 1,
              seq: 0,
              amountPaise: 150000,
              txId: 'tx-block',
            ),
            IpoEvent(
              id: 'e2',
              kind: IpoEventKind.allot,
              at: 2,
              seq: 0,
              amountPaise: 50000,
              tradeId: 'allot-trade',
            ),
            IpoEvent(
              id: 'e3',
              kind: IpoEventKind.allot,
              at: 2,
              seq: 1,
              amountPaise: 50000,
              quantity: '5',
            ),
            IpoEvent(
              id: 'e4',
              kind: IpoEventKind.sell,
              at: 3,
              seq: 0,
              amountPaise: 50000,
              txId: 'tx-ipo-sale',
              pnlTxId: 'tx-ipo-pnl',
              quantity: '5',
            ),
            IpoEvent(
              id: 'e5',
              kind: IpoEventKind.refund,
              at: 3,
              seq: 1,
              amountPaise: 40000,
              txId: 'tx-refund',
            ),
            IpoEvent(
              id: 'e6',
              kind: IpoEventKind.adjust,
              at: 4,
              seq: 0,
              amountPaise: 10000,
              txId: 'tx-adjust',
            ),
          ],
        ),
      ],
    );
    final legs = InvestmentLegs.index(s);
    expect(legs.outOfIncomeAndSpending, {'tx-ipo-pnl', 'tx-adjust'});
    expect(legs.ownersOf('tx-ipo-pnl'), [
      const LegOwner(
        txId: 'tx-ipo-pnl',
        role: InvestmentLegRole.ipoProfitOrLoss,
        ipoId: 'ipo1',
        ipoEventId: 'e4',
      ),
    ]);
    expect(legs.byRole[InvestmentLegRole.ipoBlock], {'tx-block'});
    expect(legs.byRole[InvestmentLegRole.ipoRefund], {'tx-refund'});
    expect(legs.byRole[InvestmentLegRole.ipoSale], {'tx-ipo-sale'});
    expect(legs.byRole[InvestmentLegRole.ipoAdjustment], {'tx-adjust'});
    expect(legs.ownersOf('tx-allot'), [
      const LegOwner(
        txId: 'tx-allot',
        role: InvestmentLegRole.purchase,
        tradeId: 'allot-trade',
      ),
    ]);
    expect(legs.txIds.toSet(), {
      'tx-allot',
      'tx-block',
      'tx-ipo-sale',
      'tx-ipo-pnl',
      'tx-refund',
      'tx-adjust',
    });
  });

  test(
    'IPO sale without a profit / loss entry adds nothing to the out set',
    () {
      const s = InvestmentSnapshot(
        ipos: [
          IpoApplication(
            id: 'i',
            instrumentId: 'x',
            fundingAccountId: 'bank',
            events: [
              IpoEvent(
                id: 's',
                kind: IpoEventKind.sell,
                at: 1,
                seq: 0,
                amountPaise: 100,
                txId: 'tx-s',
                quantity: '1',
              ),
            ],
          ),
        ],
      );
      expect(InvestmentLegs.index(s).outOfIncomeAndSpending, isEmpty);
    },
  );

  test('every posting role maps to a leg role and the out set matches rulings 19 and 19.1a', () {
    for (final r in PostingRole.values) {
      expect(InvestmentLegRole.ofPosting(r).name, r.name);
    }
    expect(InvestmentLegs.outOfIncomeAndSpendingRoles, {
      InvestmentLegRole.realisedGain,
      InvestmentLegRole.realisedLoss,
      InvestmentLegRole.ipoProfitOrLoss,
      InvestmentLegRole.buyCharges,
      InvestmentLegRole.sellCharges,
      InvestmentLegRole.writeOff,
      InvestmentLegRole.ipoAdjustment,
    });
  });

  test('IPO adjustment alone is out of income and spending (ruling 19.1a)', () {
    const s = InvestmentSnapshot(
      ipos: [
        IpoApplication(
          id: 'i',
          instrumentId: 'x',
          fundingAccountId: 'bank',
          events: [
            IpoEvent(
              id: 'a',
              kind: IpoEventKind.apply,
              at: 1,
              seq: 0,
              amountPaise: 1000,
              txId: 'tx-block',
            ),
            IpoEvent(
              id: 'd',
              kind: IpoEventKind.adjust,
              at: 2,
              seq: 0,
              amountPaise: 1000,
              txId: 'tx-diff',
            ),
          ],
        ),
      ],
    );
    final legs = InvestmentLegs.index(s);
    expect(legs.outOfIncomeAndSpending, {'tx-diff'});
    expect(legs.ownersOf('tx-diff'), [
      const LegOwner(
        txId: 'tx-diff',
        role: InvestmentLegRole.ipoAdjustment,
        ipoId: 'i',
        ipoEventId: 'd',
      ),
    ]);
  });

  test('view state: loading and damaged are never an empty index', () {
    expect(
      InvestmentLegsState.of(const InvestmentView()),
      isA<InvestmentLegsLoading>(),
    );
    expect(
      InvestmentLegsState.of(
        const InvestmentView(ready: true, error: 'broken'),
      ),
      isA<InvestmentLegsUnavailable>(),
    );
    final ready = InvestmentLegsState.of(const InvestmentView(ready: true));
    expect(ready, isA<InvestmentLegsReady>());
    expect((ready as InvestmentLegsReady).legs.txIds, isEmpty);
    expect(InvestmentLegs.empty.outOfIncomeAndSpending, isEmpty);
  });
}
