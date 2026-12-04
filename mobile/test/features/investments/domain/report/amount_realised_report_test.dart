import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/core/utils/dates.dart';
import 'package:orbit/features/investments/domain/investment_ledger.dart';
import 'package:orbit/features/investments/domain/investment_model.dart';
import 'package:orbit/features/investments/domain/posting.dart';
import 'package:orbit/features/investments/domain/report/amount_realised_report.dart';
import 'package:orbit/shared/ledger/domain/models.dart';

import '../../fixture.dart';

const at = 1800000000000;
Book normal({int pnl = 10000, int fee = 100, int buyFee = 500}) => Fixture().run([
  TradeDraft(
    instrumentId: 'f',
    side: TradeSide.buy,
    at: at,
    amountPaise: 100000,
    charges: ChargesAmount(buyFee),
  ),
  TradeDraft(
    instrumentId: 'f',
    side: TradeSide.sell,
    at: at + 86400000,
    amountPaise: 60000,
    brokerPnlPaise: pnl,
    charges: ChargesAmount(fee),
  ),
]);
AmountRealisedReport read(Book b, [String id = 'f']) => AmountRealisedReport.of(b.$1, b.$2, id);
AmountRealisedReady ready(Book b) => read(b) as AmountRealisedReady;
Book conversion({bool linked = true, int fee = 0, int pnl = 10000}) {
  final b = normal(fee: 0, pnl: pnl);
  final old = b.$1.trades.last;
  final removed = old.legs
      .where(
        (l) => !linked && (l.role == PostingRole.realisedGain || l.role == PostingRole.realisedLoss),
      )
      .map((l) => l.txId)
      .toSet();
  final t = old.copyWith(
    origin: TradeOrigin.converted,
    chargesPaise: fee,
    brokerGrossPaise: 61000,
    brokerChargesPaise: 777,
    brokerNetPnlPaise: 8888,
    legs: old.legs.where((l) => !removed.contains(l.txId)).toList(),
  );
  return (
    b.$1.copyWith(
      trades: [b.$1.trades.first, t],
      conversions: [
        ConversionBatch(id: 'c', at: at, platformId: 'p', tradeIds: [t.id]),
      ],
    ),
    b.$2.copyWith(
      txs: b.$2.txs.where((tx) => !removed.contains(tx.id)).toList(),
    ),
  );
}

void main() {
  test('valid huge loss plus sale charges makes limited net unavailable on overflow', () {
    const max = 0x7fffffffffffffff;
    final b = Fixture().run([
      const TradeDraft(
        instrumentId: 'f',
        side: TradeSide.buy,
        at: at,
        amountPaise: max,
      ),
      const TradeDraft(
        instrumentId: 'f',
        side: TradeSide.sell,
        at: at + 86400000,
        amountPaise: 1,
        brokerPnlPaise: 1 - max,
        charges: ChargesAmount(3),
      ),
    ]);
    expect(InvestmentLedger.validate(b.$1, b.$2), isEmpty);
    expect(read(b), isA<AmountRealisedUnavailable>());
  });
  test(
    'numeric overflow during canonical validation is safely unavailable',
    () {
      final b = normal();
      final t = b.$1.trades.last.copyWith(brokerPnlPaise: -0x8000000000000000);
      expect(
        read((b.$1.copyWith(trades: [b.$1.trades.first, t]), b.$2)),
        isA<AmountRealisedUnavailable>(),
      );
    },
  );
  test(
    'converted shared entry parts retain exact saved provenance per redemption',
    () {
      final f = Fixture();
      final b = f.run([
        const TradeDraft(
          instrumentId: 'f',
          side: TradeSide.buy,
          at: at,
          amountPaise: 100000,
        ),
        const TradeDraft(
          instrumentId: 'f',
          side: TradeSide.sell,
          at: at + 86400000,
          amountPaise: 30000,
          brokerPnlPaise: 5000,
        ),
        const TradeDraft(
          instrumentId: 'f',
          side: TradeSide.sell,
          at: at + 86400000,
          amountPaise: 30000,
          brokerPnlPaise: 5000,
        ),
      ]);
      final a = b.$1.trades[1], c = b.$1.trades[2];
      final saleId = a.legs.singleWhere((l) => l.role == PostingRole.sale).txId;
      final pnlId = a.legs.singleWhere((l) => l.role == PostingRole.realisedGain).txId;
      final removed = c.legs.map((l) => l.txId).toSet();
      final shared = [
        LegLink(PostingRole.sale, saleId, 30000),
        LegLink(PostingRole.realisedGain, pnlId, 5000),
      ];
      final next = (
        b.$1.copyWith(
          trades: [
            b.$1.trades.first,
            a.copyWith(origin: TradeOrigin.converted, legs: shared),
            c.copyWith(origin: TradeOrigin.converted, legs: shared),
          ],
          conversions: [
            ConversionBatch(
              id: 'c',
              at: at,
              platformId: 'p',
              tradeIds: [a.id, c.id],
            ),
          ],
        ),
        b.$2.copyWith(
          txs: [
            for (final tx in b.$2.txs)
              if (!removed.contains(tx.id))
                tx.id == saleId
                    ? tx.copyWith(amount: 60000)
                    : tx.id == pnlId
                    ? tx.copyWith(amount: 10000)
                    : tx,
          ],
        ),
      );
      final r = ready(next);
      expect(r.redemptions.map((row) => row.tradeId), [a.id, c.id]);
      expect(r.redemptions.map((row) => row.recordedGrossPaise), [5000, 5000]);
      expect(r.redemptions.first.entryLinks, shared);
      expect(r.redemptions.last.entryLinks.last.allocatedPaise, 5000);
    },
  );

  test('normal redemption preserves recorded broker gross and linked entry identity', () {
    final b = normal();
    final r = ready(b);
    final row = r.redemptions.single;
    expect(row.brokerPnlPaise, 10000);
    expect(row.recordedGrossPaise, 10000);
    expect(row.redeemedOn, LocalDate.fromEpochMs(at + 86400000));
    expect(row.tradeId, b.$1.trades.last.id);
    expect(row.entryLinks, b.$1.trades.last.legs);
    expect(row.entryIds, b.$1.trades.last.legs.map((l) => l.txId).toSet());
    expect(row.recordedEntryMissing, isFalse);
    expect(row.chargesPaise, 100);
    expect(row.recordedSellChargesPaise, 100);
    expect(row.recordedGrossLessKnownSellChargesPaise, 9900);
    expect(row.brokerNetPnlPaise, isNull);
    expect(r.contributions, isEmpty);
    expect(r.writeOffs, isEmpty);
  });
  test(
    'purchase charges do not change limited gross-less-sale-charges figure',
    () {
      final a = ready(normal(buyFee: 1)).redemptions.single;
      final b = ready(normal(buyFee: 999)).redemptions.single;
      expect(
        a.recordedGrossLessKnownSellChargesPaise,
        b.recordedGrossLessKnownSellChargesPaise,
      );
      expect(b.recordedGrossLessKnownSellChargesPaise, 9900);
    },
  );
  test('converted comparators remain separate from verified recorded gross and charges', () {
    final row = ready(conversion()).redemptions.single;
    expect(row.recordedGrossPaise, 10000);
    expect(row.brokerPnlPaise, 10000);
    expect(row.brokerGrossPaise, 61000);
    expect(row.saleValuePaise, 60000);
    expect(row.brokerChargesPaise, 777);
    expect(row.brokerNetPnlPaise, 8888);
    expect(row.recordedSellChargesPaise, 0);
    expect(row.recordedGrossLessKnownSellChargesPaise, 10000);
  });
  test(
    'unlinked converted P/L is retained, never counted as recorded zero',
    () {
      for (final pnl in [10000, -10000]) {
        final row = ready(conversion(linked: false, pnl: pnl)).redemptions.single;
        expect(row.brokerPnlPaise, pnl);
        expect(row.recordedGrossPaise, isNull);
        expect(row.recordedEntryMissing, isTrue);
        expect(row.recordedGrossLessKnownSellChargesPaise, isNull);
        expect(row.brokerNetPnlPaise, 8888);
      }
    },
  );
  test(
    'positive converted saved charges without a linked expense remain unknown',
    () {
      final row = ready(conversion(fee: 123)).redemptions.single;
      expect(row.chargesPaise, 123);
      expect(row.recordedSellChargesPaise, isNull);
      expect(row.recordedChargesEntryMissing, isTrue);
      expect(row.recordedGrossLessKnownSellChargesPaise, isNull);
      expect(row.recordedGrossPaise, 10000);
    },
  );
  test(
    'zero and negative P/L are known and charges can make zero gross negative',
    () {
      final zero = ready(normal(pnl: 0)).redemptions.single;
      expect(zero.recordedGrossPaise, 0);
      expect(zero.recordedEntryMissing, isFalse);
      expect(zero.recordedGrossLessKnownSellChargesPaise, -100);
      final loss = ready(normal(pnl: -3000)).redemptions.single;
      expect(loss.recordedGrossPaise, -3000);
      expect(loss.recordedGrossLessKnownSellChargesPaise, -3100);
      final convertedZero = ready(conversion(pnl: 0, linked: false)).redemptions.single;
      expect(convertedZero.recordedGrossPaise, 0);
      expect(convertedZero.recordedEntryMissing, isFalse);
    },
  );
  test('linked missing/changed P/L or charges are unavailable, not silently omitted', () {
    final b = normal();
    for (final role in [PostingRole.realisedGain, PostingRole.sellCharges]) {
      final id = b.$1.trades.last.legs.singleWhere((l) => l.role == role).txId;
      for (final txs in [
        b.$2.txs.where((t) => t.id != id).toList(),
        b.$2.txs.map((t) => t.id == id ? t.copyWith(amount: 1) : t).toList(),
      ]) {
        expect(
          read((b.$1, b.$2.copyWith(txs: txs))),
          isA<AmountRealisedUnavailable>(),
        );
      }
    }
  });
  test('broker gross disagreement with linked ledger refuses the report', () {
    final b = conversion();
    final t = b.$1.trades.last.copyWith(brokerPnlPaise: 9999);
    expect(
      read((b.$1.copyWith(trades: [b.$1.trades.first, t]), b.$2)),
      isA<AmountRealisedUnavailable>(),
    );
  });
  test('invalid amount, absent broker P/L, illegal units, overspent pool safely unavailable', () {
    final b = normal();
    final t = b.$1.trades.last;
    for (final bad in [
      t.copyWith(grossPaise: 0),
      t.copyWith(grossPaise: -1),
      t.copyWith(chargesPaise: -1),
      t.copyWith(brokerPnlPaise: null),
      t.copyWith(quantity: '1'),
      t.copyWith(brokerPnlPaise: 60001),
      t.copyWith(brokerPnlPaise: -100001),
    ]) {
      expect(
        read((b.$1.copyWith(trades: [b.$1.trades.first, bad]), b.$2)),
        isA<AmountRealisedUnavailable>(),
      );
    }
  });
  test('damage on another holding, absent/duplicate instrument, wrong mode are unavailable', () {
    final b = normal();
    expect(read(b, 'x'), isA<AmountRealisedUnavailable>());
    expect(read(b, 'missing'), isA<AmountRealisedUnavailable>());
    expect(
      read((
        b.$1.copyWith(instruments: [...b.$1.instruments, Fixture.fund]),
        b.$2,
      )),
      isA<AmountRealisedUnavailable>(),
    );
    expect(
      read((
        b.$1.copyWith(
          trades: [
            ...b.$1.trades,
            b.$1.trades.first.copyWith(instrumentId: 'missing'),
          ],
        ),
        b.$2,
      )),
      isA<AmountRealisedUnavailable>(),
    );
  });
  test('empty and buy-only holdings succeed with empty redemptions', () {
    final f = Fixture();
    expect(ready(f.initial).redemptions, isEmpty);
    final b = f.run([
      const TradeDraft(
        instrumentId: 'f',
        side: TradeSide.buy,
        at: at,
        amountPaise: 100000,
      ),
    ]);
    expect(ready(b).redemptions, isEmpty);
  });
  test(
    'contributions and converted write-offs are adjustments, not redemptions',
    () {
      final b = normal(pnl: 0, fee: 0);
      final buy = b.$1.trades.first;
      final sale = b.$1.trades.last;
      final buyId = buy.legs.singleWhere((l) => l.role == PostingRole.purchase).txId;
      final saleId = sale.legs.single.txId;
      final next = (
        b.$1.copyWith(
          trades: [
            buy.copyWith(
              origin: TradeOrigin.converted,
              cashAccountId: 'mf',
              chargesPaise: 0,
              legs: [LegLink(PostingRole.contribution, buyId)],
            ),
            sale.copyWith(
              origin: TradeOrigin.converted,
              brokerPnlPaise: 0,
              legs: [LegLink(PostingRole.writeOff, saleId)],
            ),
          ],
          conversions: [
            ConversionBatch(
              id: 'c',
              at: at,
              platformId: 'p',
              tradeIds: [buy.id, sale.id],
            ),
          ],
        ),
        b.$2.copyWith(
          txs: [
            b.$2.txs
                .singleWhere((t) => t.id == buyId)
                .copyWith(
                  type: TxType.income,
                  accountId: 'mf',
                  toAccountId: null,
                ),
            b.$2.txs.singleWhere((t) => t.id == saleId).copyWith(type: TxType.expense, toAccountId: null),
          ],
        ),
      );
      final r = ready(next);
      expect(r.redemptions, isEmpty);
      expect(r.contributions.single.signedAmountPaise, 100000);
      expect(r.writeOffs.single.signedAmountPaise, -60000);
      expect(r.contributions.single.entryIds, {buyId});
      expect(r.writeOffs.single.entryIds, {saleId});
      expect(
        () => r.contributions.single.entryLinks.clear(),
        throwsUnsupportedError,
      );
    },
  );
  test(
    'trashed trades excluded, ordering derived, canonical inputs unchanged',
    () {
      final b = normal();
      final trades = List<Trade>.of(b.$1.trades), txs = List<Tx>.of(b.$2.txs);
      final shuffled = (b.$1.copyWith(trades: trades.reversed.toList()), b.$2);
      expect(ready(shuffled).redemptions.single.tradeId, trades.last.id);
      final ids = trades.last.legs.map((l) => l.txId).toSet();
      final trashed = (
        b.$1.copyWith(
          trades: [trades.first, trades.last.copyWith(trashed: true)],
        ),
        b.$2.copyWith(txs: txs.where((t) => !ids.contains(t.id)).toList()),
      );
      expect(ready(trashed).redemptions, isEmpty);
      expect(b.$1.trades, trades);
      expect(b.$2.txs, txs);
    },
  );
  test('derived result collections are immutable', () {
    final r = ready(normal());
    expect(r.redemptions.clear, throwsUnsupportedError);
    expect(r.contributions.clear, throwsUnsupportedError);
    expect(r.writeOffs.clear, throwsUnsupportedError);
    expect(() => r.redemptions.single.entryIds.clear(), throwsUnsupportedError);
    expect(
      () => r.redemptions.single.entryLinks.clear(),
      throwsUnsupportedError,
    );
  });
}
