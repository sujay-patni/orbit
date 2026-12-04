import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/core/utils/checked_math.dart';
import 'package:orbit/features/investments/domain/investment_ledger.dart';
import 'package:orbit/features/investments/domain/investment_model.dart';
import 'package:orbit/features/investments/domain/posting.dart';
import 'package:orbit/features/investments/domain/report/realised_report.dart';
import 'package:orbit/shared/ledger/domain/models.dart';

import '../../fixture.dart';

const max = 0x7fffffffffffffff;
const maxPrice = '92233720368547758.07';
UnitRealisedReport read(Book b) => UnitRealisedReport.of(b.$1, b.$2, 'x');

void main() {
  test('valid planner extreme unit loss plus fees must not return wrapping sale or lot net', () {
    final b = Fixture().run([
      Fixture.units(TradeSide.buy, 1, '1', maxPrice),
      Fixture.units(TradeSide.sell, 2, '1', '0.01', fee: 3),
    ]);
    expect(InvestmentLedger.validate(b.$1, b.$2), isEmpty);
    final result = read(b);
    if (result is UnitRealisedReady) {
      // Diagnostic only: expected BigInt net is below int64 minimum, not a positive gain.
      expect(
        result.sales.single.recordedSaleNetPaise,
        isNegative,
        reason: 'Original Ready exposes wrapping net instead of refusing the report',
      );
    }
    expect(result, isA<UnitRealisedUnavailable>());
  });

  test('valid converted broker-versus-FIFO difference cannot wrap', () {
    final b = Fixture().run([
      Fixture.units(TradeSide.buy, 1, '1', maxPrice),
      Fixture.units(TradeSide.sell, 2, '1', '0.01'),
    ]);
    final old = b.$1.trades.last;
    final link = old.legs.singleWhere(
      (l) => l.role == PostingRole.realisedLoss,
    );
    final sale = old.copyWith(
      origin: TradeOrigin.converted,
      brokerPnlPaise: max,
      legs: [
        for (final l in old.legs) l == link ? LegLink(PostingRole.realisedGain, l.txId) : l,
      ],
    );
    final next = (
      b.$1.copyWith(
        trades: [b.$1.trades.first, sale],
        conversions: [
          ConversionBatch(
            id: 'conversion',
            at: 0,
            platformId: 'p',
            tradeIds: [sale.id],
          ),
        ],
      ),
      b.$2.copyWith(
        txs: [
          for (final tx in b.$2.txs)
            tx.id == link.txId
                ? tx.copyWith(
                    type: TxType.income,
                    categoryId: 'gain',
                    amount: max,
                  )
                : tx,
        ],
      ),
    );
    expect(InvestmentLedger.validate(next.$1, next.$2), isEmpty);
    final result = read(next);
    if (result is UnitRealisedReady) {
      expect(
        result.sales.single.differencePaise,
        isPositive,
        reason: 'Original Difference wraps a mathematically positive value',
      );
    }
    expect(result, isA<UnitRealisedUnavailable>());
  });

  test(
    'valid planner multi-lot buy-charge sum cannot wrap into a negative charge',
    () {
      final b = Fixture().run([
        Fixture.units(TradeSide.buy, 1, '1', '1', fee: max - 100),
        Fixture.units(TradeSide.buy, 2, '1', '1', fee: max - 100),
        Fixture.units(TradeSide.sell, 3, '2', '1'),
      ]);
      expect(InvestmentLedger.validate(b.$1, b.$2), isEmpty);
      final result = read(b);
      if (result is UnitRealisedReady) {
        expect(
          result.sales.single.buyChargesPaise,
          isPositive,
          reason: 'Original aggregate charge wraps negative',
        );
      }
      expect(result, isA<UnitRealisedUnavailable>());
    },
  );

  test(
    'canonical validator arithmetic exception is bounded at report factory',
    () {
      final b = Fixture().run([Fixture.units(TradeSide.buy, 1, '1', maxPrice)]);
      final old = b.$1.trades.single;
      final buy = old.copyWith(
        chargesPaise: 1,
        legs: [...old.legs, const LegLink(PostingRole.buyCharges, 'fee')],
      );
      final next = (
        b.$1.copyWith(trades: [buy]),
        b.$2.copyWith(
          txs: [
            ...b.$2.txs,
            const Tx(
              id: 'fee',
              type: TxType.expense,
              date: 1,
              accountId: 'wallet',
              amount: 1,
              categoryId: 'fees',
              note: '',
              description: '',
              createdAt: 0,
              updatedAt: 0,
            ),
          ],
        ),
      );
      expect(
        () => InvestmentLedger.validate(next.$1, next.$2),
        throwsA(isA<OverflowError>()),
      );
      expect(read(next), isA<UnitRealisedUnavailable>());
    },
  );
  test('three max-cost planner buys must not publish a positively wrapped sale cost', () {
    final b = Fixture().run([
      Fixture.units(TradeSide.buy, 1, '1', maxPrice),
      Fixture.units(TradeSide.buy, 2, '1', maxPrice),
      Fixture.units(TradeSide.buy, 3, '1', maxPrice),
      Fixture.units(TradeSide.sell, 4, '3', '0.01'),
    ]);
    expect(InvestmentLedger.validate(b.$1, b.$2), isEmpty);
    expect(read(b), isA<UnitRealisedUnavailable>());
  });
  test('representable min net boundary remains Ready and all lazy getters are safe', () {
    final b = Fixture().run([
      Fixture.units(TradeSide.buy, 1, '1', maxPrice),
      Fixture.units(TradeSide.sell, 2, '1', '0.01', fee: 2),
    ]);
    expect(InvestmentLedger.validate(b.$1, b.$2), isEmpty);
    final row = (read(b) as UnitRealisedReady).sales.single;
    expect(row.recordedSaleNetPaise, -0x8000000000000000);
    expect(row.recalculatedSaleNetPaise, -0x8000000000000000);
    expect(row.lots.single.netPaise, -0x8000000000000000);
    expect(row.differencePaise, 0);
  });
  test('aggregate charges exactly max remain known positive and net known negative', () {
    final b = Fixture().run([
      Fixture.units(TradeSide.buy, 1, '1', '1', fee: max - 100),
      Fixture.units(TradeSide.buy, 2, '1', '1', fee: 100),
      Fixture.units(TradeSide.sell, 3, '2', '1'),
    ]);
    expect(InvestmentLedger.validate(b.$1, b.$2), isEmpty);
    final row = (read(b) as UnitRealisedReady).sales.single;
    expect(row.buyChargesPaise, max);
    expect(row.recordedSaleNetPaise, -max);
    expect(row.recalculatedSaleNetPaise, -max);
  });
  test('unlinked max broker comparator preserves missing recorded null without Difference', () {
    final b = Fixture().run([
      Fixture.units(TradeSide.buy, 1, '1', maxPrice),
      Fixture.units(TradeSide.sell, 2, '1', '0.01'),
    ]);
    final old = b.$1.trades.last;
    final pnl = old.legs.singleWhere((l) => l.role == PostingRole.realisedLoss);
    final sale = old.copyWith(
      origin: TradeOrigin.converted,
      brokerPnlPaise: max,
      legs: old.legs.where((l) => l != pnl).toList(),
    );
    final next = (
      b.$1.copyWith(
        trades: [b.$1.trades.first, sale],
        conversions: [
          ConversionBatch(
            id: 'conversion',
            at: 0,
            platformId: 'p',
            tradeIds: [sale.id],
          ),
        ],
      ),
      b.$2.copyWith(txs: b.$2.txs.where((tx) => tx.id != pnl.txId).toList()),
    );
    expect(InvestmentLedger.validate(next.$1, next.$2), isEmpty);
    final row = (read(next) as UnitRealisedReady).sales.single;
    expect(row.brokerPnlPaise, max);
    expect(row.recordedGrossPaise, isNull);
    expect(row.differencePaise, isNull);
    expect(row.recordedSaleNetPaise, isNull);
    expect(row.recalculatedSaleNetPaise, 1 - max);
  });
}
