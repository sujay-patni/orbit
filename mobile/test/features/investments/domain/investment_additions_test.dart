// Financial-history cases from InvestmentAdditionsTest.kt. No personal data.
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/core/utils/exact_decimal.dart';
import 'package:orbit/features/investments/domain/holdings.dart';
import 'package:orbit/features/investments/domain/investment_flows.dart';
import 'package:orbit/features/investments/domain/investment_guard.dart';
import 'package:orbit/features/investments/domain/investment_ledger.dart';
import 'package:orbit/features/investments/domain/investment_model.dart';
import 'package:orbit/features/investments/domain/ipo.dart';
import 'package:orbit/features/investments/domain/posting.dart';
import 'package:orbit/shared/ledger/domain/entry_write_request.dart';
import 'package:orbit/shared/ledger/domain/models.dart';

import '../fixture.dart';

void main() {
  const day = 86400000;
  const a = Instrument(
    id: 'a',
    platformId: 'p',
    name: 'Alpha',
    kind: AssetKind.stock,
    mode: HoldingMode.units,
  );
  const b = Instrument(
    id: 'b',
    platformId: 'p',
    name: 'Beta',
    kind: AssetKind.stock,
    mode: HoldingMode.units,
  );
  const f1 = Instrument(
    id: 'f1',
    platformId: 'p',
    name: 'Fund one',
    kind: AssetKind.mf,
    mode: HoldingMode.amount,
  );
  const f2 = Instrument(
    id: 'f2',
    platformId: 'p',
    name: 'Fund two',
    kind: AssetKind.mf,
    mode: HoldingMode.amount,
  );
  const pf = Instrument(
    id: 'pfi',
    platformId: 'pf',
    name: 'Provident fund',
    kind: AssetKind.other,
    mode: HoldingMode.amount,
  );
  const pfPlatform = Platform(
    id: 'pf',
    name: 'PF',
    fundingAccountId: null,
    stocksAccountId: null,
    otherAccountId: 'pfacc',
  );
  final instruments = [a, b, f1, f2, pf];
  Tx tx(
    String id,
    String type,
    int at,
    String from,
    int amount, [
    String? to,
  ]) => Tx(
    id: id,
    type: type,
    date: at,
    accountId: from,
    toAccountId: to,
    amount: amount,
    createdAt: 0,
    updatedAt: 0,
  );
  OrbitData data(List<Tx> txs) {
    final f = Fixture();
    return f.data.copyWith(
      accounts: [...f.data.accounts, Fixture.account('pfacc')],
      txs: txs,
    );
  }

  Trade trade(
    String id,
    Instrument i,
    TradeSide side,
    int at,
    String? q,
    int gross,
    String cash,
    List<LegLink> legs, {
    int? pnl,
    int seq = 0,
    TradeOrigin origin = TradeOrigin.converted,
  }) => Trade(
    id: id,
    instrumentId: i.id,
    side: side,
    at: at,
    seq: seq,
    quantity: q,
    price: q == null ? null : '100',
    grossPaise: gross,
    chargesPaise: 0,
    brokerPnlPaise: pnl,
    cashAccountId: cash,
    origin: origin,
    legs: legs,
  );
  InvestmentSnapshot snap(
    List<Trade> trades, [
    List<IpoApplication> ipos = const [],
  ]) {
    final groups = <String, List<String>>{};
    for (final t in trades.where((t) => t.origin == TradeOrigin.converted)) {
      final p = instruments.singleWhere((i) => i.id == t.instrumentId).platformId;
      groups.putIfAbsent(p, () => []).add(t.id);
    }
    return InvestmentSnapshot(
      platforms: [Fixture.platform, pfPlatform],
      instruments: instruments,
      trades: trades,
      ipos: ipos,
      conversions: [
        for (final e in groups.entries)
          ConversionBatch(
            id: 'c-${e.key}',
            at: 0,
            platformId: e.key,
            tradeIds: e.value,
          ),
      ],
    );
  }

  final buyA = tx('ba', TxType.transfer, day, 'wallet', 100000, 'stocks');
  final buyB = tx('bb', TxType.transfer, day, 'wallet', 50000, 'stocks');
  final sale = tx('s', TxType.transfer, 5 * day, 'stocks', 170000, 'wallet');
  final gain = tx('g', TxType.income, 5 * day + 1000, 'stocks', 20000);
  final ledger = data([buyA, buyB, sale, gain]);
  final trades = [
    trade('t1', a, TradeSide.buy, day, '10', 100000, 'wallet', [
      const LegLink(PostingRole.purchase, 'ba'),
    ]),
    trade('t2', b, TradeSide.buy, day, '5', 50000, 'wallet', [
      const LegLink(PostingRole.purchase, 'bb'),
    ], seq: 1),
    trade('t3', a, TradeSide.sell, 5 * day, '10', 115000, 'wallet', [
      const LegLink(PostingRole.sale, 's', 115000),
      const LegLink(PostingRole.realisedGain, 'g', 15000),
    ], pnl: 15000),
    trade(
      't4',
      b,
      TradeSide.sell,
      5 * day,
      '5',
      55000,
      'wallet',
      [
        const LegLink(PostingRole.sale, 's', 55000),
        const LegLink(PostingRole.realisedGain, 'g', 5000),
      ],
      pnl: 5000,
      seq: 1,
    ),
  ];
  test('shared converted rows with exact allocations are valid', () {
    expect(InvestmentLedger.validate(snap(trades), ledger), isEmpty);
    final h = Holdings.of(snap(trades)).singleWhere((h) => h.instrument.id == 'a');
    expect(h.costPaise, 0);
    expect(h.realisedPaise, 15000);
  });
  test('shared allocation parts must be explicit and add up', () {
    final wrong = [
      for (final t in trades)
        if (t.id == 't4')
          t.copyWith(
            grossPaise: 54000,
            legs: [
              const LegLink(PostingRole.sale, 's', 54000),
              const LegLink(PostingRole.realisedGain, 'g', 5000),
            ],
          )
        else
          t,
    ];
    expect(
      InvestmentLedger.validate(
        snap(wrong),
        ledger,
      ).any((s) => s.contains("don't add up to the entry")),
      isTrue,
    );
    final missing = [
      for (final t in trades)
        if (t.id == 't4')
          t.copyWith(
            legs: [
              const LegLink(PostingRole.sale, 's'),
              const LegLink(PostingRole.realisedGain, 'g', 5000),
            ],
          )
        else
          t,
    ];
    expect(
      InvestmentLedger.validate(
        snap(missing),
        ledger,
      ).any((s) => s.contains('needs its part')),
      isTrue,
    );
    final unshared = [
      for (final t in trades) t.copyWith(legs: [for (final l in t.legs) LegLink(l.role, l.txId)]),
    ];
    expect(
      InvestmentLedger.validate(
        snap(unshared),
        ledger,
      ).any((s) => s.startsWith('Entry s belongs to trades')),
      isTrue,
    );
  });
  test('only converted trades can share rows', () {
    final manual = [
      for (final t in trades) t.id == 't3' ? t.copyWith(origin: TradeOrigin.manual) : t,
    ];
    expect(
      InvestmentLedger.validate(
        snap(manual),
        ledger,
      ).any((s) => s.contains('only converted trades can share')),
      isTrue,
    );
  });
  test('shared groups delete and restore as a whole', () {
    final s = snap(trades);
    final trash = InvestmentLedger.planTrash(s, ledger, 't3') as PlanOk;
    expect(
      trash.snapshot.trades.where((t) => t.trashed).map((t) => t.id).toSet(),
      {'t3', 't4'},
    );
    expect(trash.trashTxIds.toSet(), {'s', 'g'});
    final after = ledger.copyWith(
      txs: ledger.txs.where((t) => !trash.trashTxIds.contains(t.id)).toList(),
    );
    expect(InvestmentLedger.validate(trash.snapshot, after), isEmpty);
    expect(InvestmentGuard.purge(trash.snapshot, ['s']), isA<PurgeRefused>());
    expect(
      (InvestmentGuard.purge(trash.snapshot, ['s', 'g']) as PurgeOk).tradeIds.toSet(),
      {'t3', 't4'},
    );
    final restore = InvestmentLedger.planRestore(trash.snapshot, after, 't4', [
      sale,
      gain,
    ]) as PlanOk;
    expect(restore.snapshot.trades.every((t) => !t.trashed), isTrue);
    expect(restore.restoreTxIds.toSet(), {'s', 'g'});
    expect(InvestmentLedger.planTrash(s, ledger, 't1'), isA<PlanFailed>());
  });
  test('shared rows are guarded for all their trades', () async {
    final s = snap(trades);
    Future<Tx?> current(String id) async => ledger.txs.where((t) => t.id == id).firstOrNull;
    expect(
      await InvestmentGuard.issue(
        s,
        SingleEntry(sale.copyWith(amount: 1)),
        current,
      ),
      InvestmentGuard.message,
    );
    expect(
      await InvestmentGuard.issue(
        s,
        SingleEntry(sale.copyWith(note: 'renamed')),
        current,
      ),
      isNull,
    );
    expect(
      await InvestmentGuard.bulkIssue(s, [sale.copyWith(amount: 1)], current),
      InvestmentGuard.message,
    );
    expect(
      await InvestmentGuard.bulkIssue(s, [
        sale.copyWith(note: 'renamed'),
      ], current),
      isNull,
    );
    expect(InvestmentGuard.trashIssue(s, ['g']), InvestmentGuard.deleteMessage);
  });
  test('one fund-redemption row can cover distinct funds', () {
    final rows = data([
      tx('p1', TxType.transfer, day, 'wallet', 10000, 'mf'),
      tx('p2', TxType.transfer, day, 'wallet', 20000, 'mf'),
      tx('r', TxType.transfer, 3 * day, 'mf', 30015, 'bank'),
    ]);
    final ts = [
      trade('m1', f1, TradeSide.buy, day, null, 10000, 'wallet', [
        const LegLink(PostingRole.purchase, 'p1'),
      ]),
      trade('m2', f2, TradeSide.buy, day, null, 20000, 'wallet', [
        const LegLink(PostingRole.purchase, 'p2'),
      ], seq: 1),
      trade('m3', f1, TradeSide.sell, 3 * day, null, 10000, 'bank', [
        const LegLink(PostingRole.sale, 'r', 10000),
      ], pnl: 0),
      trade(
        'm4',
        f2,
        TradeSide.sell,
        3 * day,
        null,
        20015,
        'bank',
        [const LegLink(PostingRole.sale, 'r', 20015)],
        pnl: 15,
        seq: 1,
      ),
    ];
    expect(InvestmentLedger.validate(snap(ts), rows), isEmpty);
    expect(
      Holdings.of(snap(ts)).where((h) => h.instrument.kind == AssetKind.mf).every((h) => h.costPaise == 0),
      isTrue,
    );
  });
  test('written-off sales can share one expense and preserve loss', () {
    final rows = data([
      buyA,
      buyB,
      tx('w', TxType.expense, 9 * day, 'stocks', 150000),
    ]);
    final ts = [
      ...trades.take(2),
      trade('w1', a, TradeSide.sell, 9 * day, '10', 100000, 'wallet', [
        const LegLink(PostingRole.writeOff, 'w', 100000),
      ]),
      trade('w2', b, TradeSide.sell, 9 * day, '5', 50000, 'wallet', [
        const LegLink(PostingRole.writeOff, 'w', 50000),
      ], seq: 1),
    ];
    expect(InvestmentLedger.validate(snap(ts), rows), isEmpty);
    final h = Holdings.of(snap(ts)).singleWhere((h) => h.instrument.id == 'a');
    expect(h.quantity!.signum, 0);
    expect(h.realisedPaise, -100000);
    expect(
      InvestmentLedger.validate(
        snap(ts),
        rows.copyWith(
          txs: [
            for (final t in rows.txs) t.id == 'w' ? t.copyWith(type: TxType.income) : t,
          ],
        ),
      ),
      isNotEmpty,
    );
    final manual = [
      for (final t in ts)
        t.id == 'w1'
            ? t.copyWith(
                origin: TradeOrigin.manual,
                legs: [const LegLink(PostingRole.writeOff, 'w')],
              )
            : t,
    ];
    expect(
      InvestmentLedger.validate(
        snap(manual),
        rows,
      ).any((s) => s.contains('only a converted sale can be written off')),
      isTrue,
    );
  });
  final pfTrades = [
    trade('pf1', pf, TradeSide.buy, day, null, 200000, 'pfacc', [
      const LegLink(PostingRole.contribution, 'c1'),
    ]),
    trade('pf2', pf, TradeSide.buy, 31 * day, null, 250000, 'pfacc', [
      const LegLink(PostingRole.contribution, 'c2'),
    ]),
  ];
  test('PF contributions remain amount-only holdings and post as income', () {
    final rows = data([
      tx('c1', TxType.income, day, 'pfacc', 200000),
      tx('c2', TxType.income, 31 * day, 'pfacc', 250000),
    ]);
    expect(InvestmentLedger.validate(snap(pfTrades), rows), isEmpty);
    expect(
      Holdings.of(snap(pfTrades), platformId: 'pf').single.costPaise,
      450000,
    );
    final changed = rows.copyWith(
      txs: [
        for (final t in rows.txs) t.id == 'c2' ? t.copyWith(amount: 300000) : t,
      ],
    );
    expect(
      InvestmentLedger.validate(
        snap(pfTrades),
        changed,
      ).any((s) => s.contains('CONTRIBUTION')),
      isTrue,
    );
    var n = 0;
    final plan = InvestmentLedger.planTrade(
      snap(pfTrades),
      rows,
      const TradeDraft(
        instrumentId: 'pfi',
        side: TradeSide.buy,
        at: 61 * day,
        amountPaise: 600000,
      ),
      () => 'n${n++}',
      0,
    ) as PlanOk;
    expect(plan.upsertTxs.single.type, TxType.income);
    expect(plan.upsertTxs.single.accountId, 'pfacc');
    expect(plan.trade!.legs.single.role, PostingRole.contribution);
  });
  test('single other holding follows its account balance', () {
    final s = snap(pfTrades.take(1).toList());
    expect(
      Holdings.of(s).singleWhere((h) => h.instrument.id == 'pfi').costPaise,
      200000,
    );
    final h = Holdings.of(
      s,
      accountBalances: {'pfacc': 260000},
    ).singleWhere((h) => h.instrument.id == 'pfi');
    expect(h.costPaise, 260000);
    expect(h.followsAccount, isTrue);
    expect(
      Holdings.of(
        s,
        accountBalances: {'stocks': 1, 'mf': 1},
      ).any((h) => h.instrument.kind != AssetKind.other && h.followsAccount),
      isFalse,
    );
  });
  test('two other holdings on one account keep separate costs', () {
    final s = snap(pfTrades.take(1).toList());
    final both = s.copyWith(
      instruments: [
        ...s.instruments,
        const Instrument(
          id: 'pfj',
          platformId: 'pf',
          name: 'Second',
          kind: AssetKind.other,
          mode: HoldingMode.amount,
        ),
      ],
    );
    final h = Holdings.of(
      both,
      accountBalances: {'pfacc': 999000},
    ).singleWhere((h) => h.instrument.id == 'pfi');
    expect(h.costPaise, 200000);
    expect(h.followsAccount, isFalse);
  });
  test('platform requires a holding account and shares require funding', () {
    const bare = InvestmentSnapshot(
      platforms: [
        Platform(
          id: 'x',
          name: 'X',
          fundingAccountId: 'wallet',
          stocksAccountId: null,
        ),
      ],
    );
    expect(
      InvestmentLedger.validate(bare, data([])).any(
        (s) => s.contains('needs a shares, funds or other holdings account'),
      ),
      isTrue,
    );
    const noMoney = InvestmentSnapshot(
      platforms: [
        Platform(
          id: 'x',
          name: 'X',
          fundingAccountId: null,
          stocksAccountId: 'stocks',
        ),
      ],
    );
    expect(
      InvestmentLedger.validate(
        noMoney,
        data([]),
      ).any((s) => s.contains('choose the account that pays')),
      isTrue,
    );
    final unitsPf = InvestmentSnapshot(
      platforms: [pfPlatform],
      instruments: [pf.copyWith(mode: HoldingMode.units)],
    );
    expect(
      InvestmentLedger.validate(
        unitsPf,
        data([]),
      ).any((s) => s.contains('amount only')),
      isTrue,
    );
    expect(
      InvestmentLedger.validate(
        const InvestmentSnapshot(platforms: [pfPlatform], instruments: [pf]),
        data([]),
      ),
      isEmpty,
    );
  });
  final ipoRows = data([
    tx('ap', TxType.transfer, day, 'bank', 600000, 'ipo'),
    tx('rf', TxType.transfer, 3 * day, 'ipo', 400000, 'bank'),
    tx('sl', TxType.transfer, 5 * day, 'ipo', 145000, 'wallet'),
    tx('ls', TxType.expense, 5 * day + 10, 'ipo', 5000),
    tx('df', TxType.expense, 6 * day, 'ipo', 50000),
  ]);
  IpoApplication ipo(bool closed, [int sellCost = 150000]) => IpoApplication(
    id: 'i',
    instrumentId: 'a',
    fundingAccountId: 'bank',
    closed: closed,
    events: [
      const IpoEvent(
        id: 'e1',
        kind: IpoEventKind.apply,
        at: day,
        seq: 0,
        amountPaise: 600000,
        txId: 'ap',
      ),
      const IpoEvent(
        id: 'e2',
        kind: IpoEventKind.refund,
        at: 3 * day,
        seq: 0,
        amountPaise: 400000,
        txId: 'rf',
      ),
      const IpoEvent(
        id: 'e3',
        kind: IpoEventKind.allot,
        at: 4 * day,
        seq: 0,
        amountPaise: 150000,
        quantity: '10',
      ),
      IpoEvent(
        id: 'e4',
        kind: IpoEventKind.sell,
        at: 5 * day,
        seq: 0,
        amountPaise: sellCost,
        txId: 'sl',
        pnlTxId: 'ls',
        quantity: '10',
      ),
      const IpoEvent(
        id: 'e5',
        kind: IpoEventKind.adjust,
        at: 6 * day,
        seq: 0,
        amountPaise: 50000,
        txId: 'df',
      ),
    ],
  );
  test(
    'shares sold directly from IPO account close at zero after adjustment',
    () {
      expect(
        InvestmentLedger.validate(snap([], [ipo(true)]), ipoRows),
        isEmpty,
      );
      final state = InvestmentFlows.ipoState(snap([]), ipo(true))!;
      expect(state.outstandingPaise, 0);
      expect(state.adjustedPaise, 50000);
      expect(state.heldQuantity.compareTo(ExactDecimal.zero), 0);
      expect(
        InvestmentLedger.ownedTxIds(snap([], [ipo(true)])),
        containsAll(['sl', 'ls', 'df']),
      );
      expect(
        InvestmentLedger.validate(snap([], [ipo(false, 145000)]), ipoRows),
        isNotEmpty,
      );
      final noAdjust = ipo(true).copyWith(events: ipo(true).events.take(4).toList());
      expect(
        InvestmentLedger.validate(
          snap([], [noAdjust]),
          ipoRows.copyWith(
            txs: ipoRows.txs.where((t) => t.id != 'df').toList(),
          ),
        ).any((s) => s.contains('outstanding')),
        isTrue,
      );
    },
  );
  test(
    'held IPO shares and adjustment replay enforce exact remaining cost',
    () {
      final r = Ipo.replay([
        const IpoApply(1, 0, 1000),
        IpoAllotHeld(2, 0, ExactDecimal.parse('4'), 800),
        IpoSell(3, 0, ExactDecimal.parse('2'), 400),
      ]) as IpoReplayOk;
      expect(r.state.heldPaise, 400);
      expect(r.state.canClose, isFalse);
      expect(
        Ipo.replay([
          const IpoApply(1, 0, 1000),
          IpoAllotHeld(2, 0, ExactDecimal.parse('4'), 800),
          IpoSell(3, 0, ExactDecimal.parse('4'), 700),
        ]),
        isA<IpoReplayInvalid>(),
      );
      expect(
        Ipo.replay([const IpoApply(1, 0, 1000), const IpoAdjust(2, 0, 1001)]),
        isA<IpoReplayInvalid>(),
      );
      expect(
        (Ipo.replay([
          const IpoApply(1, 0, 1000),
          const IpoRefund(2, 0, 400),
          const IpoRefund(3, 0, 600),
        ]) as IpoReplayOk).state.canClose,
        isTrue,
      );
    },
  );
  test('IPO entry cannot also belong to a trade', () {
    final t = trade('x', a, TradeSide.buy, 5 * day, '10', 145000, 'ipo', [
      const LegLink(PostingRole.purchase, 'sl'),
    ]);
    expect(
      InvestmentLedger.validate(
        snap([t], [ipo(true)]),
        ipoRows,
      ).any((s) => s.contains('belongs to an IPO and a trade')),
      isTrue,
    );
  });
  test('broker display figures belong only to converted trades', () {
    final withBroker = [
      for (final t in trades)
        t.id == 't3'
            ? t.copyWith(
                brokerGrossPaise: 116000,
                brokerChargesPaise: 1234,
                brokerNetPnlPaise: 14766,
              )
            : t,
    ];
    expect(InvestmentLedger.validate(snap(withBroker), ledger), isEmpty);
    final manual = InvestmentSnapshot(
      platforms: [Fixture.platform],
      instruments: [a],
      trades: [
        trade(
          'm',
          a,
          TradeSide.buy,
          day,
          '1',
          100,
          'wallet',
          [],
          origin: TradeOrigin.manual,
        ).copyWith(brokerGrossPaise: 100),
      ],
    );
    expect(
      InvestmentLedger.validate(
        manual,
        data([]),
      ).any((s) => s.contains('broker figures are only for converted trades')),
      isTrue,
    );
  });
}
