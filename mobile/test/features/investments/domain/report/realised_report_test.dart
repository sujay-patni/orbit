import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/core/utils/dates.dart';
import 'package:orbit/core/utils/exact_decimal.dart';
import 'package:orbit/features/investments/domain/investment_model.dart';
import 'package:orbit/features/investments/domain/posting.dart';
import 'package:orbit/features/investments/domain/report/realised_report.dart';
import 'package:orbit/shared/ledger/domain/models.dart';

import '../../fixture.dart';

int day(String value) => LocalDate.parse(value).startOfDayEpochMs;
UnitRealisedReady report(Book book) => UnitRealisedReport.of(book.$1, book.$2, 'x') as UnitRealisedReady;

Book example1() => Fixture().run([
  Fixture.units(TradeSide.buy, day('2025-06-10'), '10', '1000', fee: 2000),
  Fixture.units(TradeSide.buy, day('2026-01-15'), '10', '1200', fee: 2400),
  Fixture.units(TradeSide.sell, day('2026-08-20'), '15', '1500', fee: 3000),
]);

Book converted({bool linked = true}) {
  final book = Fixture().run([
    Fixture.units(TradeSide.buy, day('2025-01-01'), '10', '1000'),
    Fixture.units(TradeSide.sell, day('2025-02-01'), '10', '1230'),
  ]);
  final sale = book.$1.trades.last;
  final pnlId = sale.legs.singleWhere((l) => l.role == PostingRole.realisedGain).txId;
  return (
    book.$1.copyWith(
      conversions: [
        ConversionBatch(
          id: 'conversion',
          at: 0,
          platformId: 'p',
          tradeIds: [sale.id],
        ),
      ],
      trades: [
        book.$1.trades.first,
        sale.copyWith(
          origin: TradeOrigin.converted,
          brokerPnlPaise: 231000,
          brokerNetPnlPaise: 229500,
          legs: sale.legs.where((l) => linked || l.txId != pnlId).toList(),
        ),
      ],
    ),
    book.$2.copyWith(
      txs: [
        for (final tx in book.$2.txs)
          if (tx.id != pnlId) tx else if (linked) tx.copyWith(amount: 231000),
      ],
    ),
  );
}

void main() {
  test(
    'E1 joins FIFO buy dates, held calendar days, cost and both charge shares',
    () {
      final book = example1();
      final result = report(book);
      final sale = result.sales.single;
      expect(sale.recordedGrossPaise, 650000);
      expect(sale.recalculatedGrossPaise, 650000);
      expect(sale.differencePaise, 0);
      expect(sale.buyChargesPaise, 3200);
      expect(sale.sellChargesPaise, 3000);
      expect(sale.recordedSaleNetPaise, 643800);
      expect(sale.recalculatedSaleNetPaise, 643800);
      expect(
        sale.lots.map((l) => l.buyTradeId),
        book.$1.trades.take(2).map((t) => t.id),
      );
      expect(sale.lots.map((l) => l.boughtOn.toString()), [
        '2025-06-10',
        '2026-01-15',
      ]);
      expect(sale.lots.map((l) => l.daysHeld), [436, 217]);
      expect(sale.lots.map((l) => l.quantity.toPlainString()), ['10', '5']);
      expect(sale.lots.map((l) => l.saleValuePaise), [1500000, 750000]);
      expect(sale.lots.map((l) => l.costPaise), [1000000, 600000]);
      expect(sale.lots.map((l) => l.grossPaise), [500000, 150000]);
      expect(result.openLots.single.quantity, ExactDecimal.fromInt(5));
      expect(result.openLots.single.chargesPaise, 1200);
      expect(
        sale.entryIds,
        book.$1.trades.last.legs.map((l) => l.txId).toSet(),
      );
      expect(result.writeOffs, isEmpty);
    },
  );

  test(
    'E2 sale net includes old buy charges without moving their booked dates',
    () {
      final book = Fixture().run([
        Fixture.units(
          TradeSide.buy,
          day('2026-10-01'),
          '10',
          '100',
          fee: 10000,
        ),
        Fixture.units(
          TradeSide.sell,
          day('2026-11-01'),
          '10',
          '150',
          fee: 2000,
        ),
      ]);
      final sale = report(book).sales.single;
      expect(sale.recordedGrossPaise, 50000);
      expect(sale.recordedSaleNetPaise, 38000);
      expect(book.$1.trades.first.at, day('2026-10-01'));
      expect(sale.soldOn, LocalDate(2026, 11, 1));
    },
  );

  test('E3 preserves converted recorded P/L and broker net comparator', () {
    final sale = report(converted()).sales.single;
    expect(sale.recordedGrossPaise, 231000);
    expect(sale.recalculatedGrossPaise, 230000);
    expect(sale.differencePaise, 1000);
    expect(sale.brokerNetPnlPaise, 229500);
    expect(sale.recordedSaleNetPaise, 231000);
    expect(sale.recordedEntryMissing, isFalse);
  });

  test(
    'unlinked converted broker P/L is retained but never counted as recorded',
    () {
      final sale = report(converted(linked: false)).sales.single;
      expect(sale.brokerPnlPaise, 231000);
      expect(sale.recordedGrossPaise, isNull);
      expect(sale.recordedSaleNetPaise, isNull);
      expect(sale.differencePaise, isNull);
      expect(sale.recordedEntryMissing, isTrue);
      expect(sale.recalculatedGrossPaise, 230000);
    },
  );

  test('converted without a broker override keeps derived P/L separate from the ledger', () {
    final book = Fixture().run([
      Fixture.units(TradeSide.buy, 1, '1', '100'),
      Fixture.units(TradeSide.sell, 2, '1', '110'),
    ]);
    final oldSale = book.$1.trades.last;
    final pnlId = oldSale.legs.singleWhere((l) => l.role == PostingRole.realisedGain).txId;
    final sale = oldSale.copyWith(
      origin: TradeOrigin.converted,
      legs: oldSale.legs.where((l) => l.txId != pnlId).toList(),
    );
    final next = (
      book.$1.copyWith(
        conversions: [
          ConversionBatch(
            id: 'conversion',
            at: 0,
            platformId: 'p',
            tradeIds: [sale.id],
          ),
        ],
        trades: [book.$1.trades.first, sale],
      ),
      book.$2.copyWith(txs: book.$2.txs.where((t) => t.id != pnlId).toList()),
    );
    expect(report(next).sales.single.recordedGrossPaise, isNull);
    expect(report(next).sales.single.recalculatedGrossPaise, 1000);
  });

  test('zero P/L legitimately needs no gain or loss entry', () {
    final book = Fixture().run([
      Fixture.units(TradeSide.buy, 1, '1', '100'),
      Fixture.units(TradeSide.sell, 2, '1', '100'),
    ]);
    final sale = report(book).sales.single;
    expect(sale.recordedGrossPaise, 0);
    expect(sale.recordedEntryMissing, isFalse);
  });

  test('negative P/L and sale charges agree with lot-level net', () {
    final book = Fixture().run([
      Fixture.units(TradeSide.buy, 1, '2', '100', fee: 7),
      Fixture.units(TradeSide.sell, 2, '2', '90', fee: 3),
    ]);
    final sale = report(book).sales.single;
    expect(sale.recordedGrossPaise, -2000);
    expect(sale.recordedSaleNetPaise, -2010);
    expect(sale.lots.single.netPaise, -2010);
  });

  test('paise rounding is conserved across three lots and a partial sale', () {
    final book = Fixture().run([
      Fixture.units(TradeSide.buy, 1, '1', '0.01', fee: 1),
      Fixture.units(TradeSide.buy, 2, '1', '0.01', fee: 1),
      Fixture.units(TradeSide.buy, 3, '2', '0.01', fee: 1),
      Fixture.units(TradeSide.sell, 4, '3', '0.005', fee: 1),
      Fixture.units(TradeSide.sell, 5, '1', '0.01'),
    ]);
    final result = report(book);
    final sale = result.sales.first;
    expect(sale.lots.fold(0, (s, l) => s + l.saleValuePaise), 2);
    expect(sale.sellChargesPaise, 1);
    expect(
      sale.lots.fold(0, (s, l) => s + l.grossPaise),
      sale.recalculatedGrossPaise,
    );
    expect(
      sale.lots.fold(0, (s, l) => s + l.netPaise),
      sale.recalculatedSaleNetPaise,
    );
    expect(result.sales.fold(0, (s, row) => s + row.buyChargesPaise), 3);
    expect(result.openLots, isEmpty);
  });

  test('same-day sequence wins over input list order', () {
    final book = Fixture().run([
      Fixture.units(TradeSide.buy, 1, '1', '100'),
      Fixture.units(TradeSide.buy, 1, '1', '200'),
      Fixture.units(TradeSide.sell, 1, '1', '150'),
    ]);
    final scrambled = (
      book.$1.copyWith(trades: book.$1.trades.reversed.toList()),
      book.$2,
    );
    final sale = report(scrambled).sales.single;
    expect(sale.lots.single.buyTradeId, book.$1.trades.first.id);
    expect(sale.recordedGrossPaise, 5000);
    expect(sale.lots.single.daysHeld, 0);
  });

  test('days held use calendar dates across leap day', () {
    final book = Fixture().run([
      Fixture.units(TradeSide.buy, day('2024-02-28'), '1', '100'),
      Fixture.units(TradeSide.sell, day('2024-03-01'), '1', '100'),
    ]);
    expect(report(book).sales.single.lots.single.daysHeld, 2);
  });

  test('write-off is an adjustment with no sale proceeds', () {
    final book = Fixture().run([
      Fixture.units(TradeSide.buy, 1, '2', '100'),
      Fixture.units(TradeSide.sell, 2, '2', '100'),
    ]);
    final sale = book.$1.trades.last;
    final id = sale.legs.single.txId;
    final next = (
      book.$1.copyWith(
        conversions: [
          ConversionBatch(
            id: 'conversion',
            at: 0,
            platformId: 'p',
            tradeIds: [sale.id],
          ),
        ],
        trades: [
          book.$1.trades.first,
          sale.copyWith(
            origin: TradeOrigin.converted,
            legs: [LegLink(PostingRole.writeOff, id)],
          ),
        ],
      ),
      book.$2.copyWith(
        txs: [
          for (final tx in book.$2.txs)
            tx.id != id
                ? tx
                : tx.copyWith(
                    type: TxType.expense,
                    toAccountId: null,
                    categoryId: 'loss',
                  ),
        ],
      ),
    );
    final result = report(next);
    expect(result.sales, isEmpty);
    expect(result.writeOffs.single.recordedGrossPaise, -20000);
    expect(result.writeOffs.single.lots.single.saleValuePaise, 0);
    expect(result.openLots, isEmpty);
  });

  test('trashed sales are excluded and no data is mutated', () {
    final book = example1();
    final originalTrades = List<Trade>.of(book.$1.trades);
    final originalTxs = List<Tx>.of(book.$2.txs);
    final sale = book.$1.trades.last;
    final ids = sale.legs.map((l) => l.txId).toSet();
    final next = (
      book.$1.copyWith(
        trades: [...book.$1.trades.take(2), sale.copyWith(trashed: true)],
      ),
      book.$2.copyWith(
        txs: book.$2.txs.where((t) => !ids.contains(t.id)).toList(),
      ),
    );
    final result = report(next);
    expect(result.sales, isEmpty);
    expect(result.openLots.length, 2);
    expect(book.$1.trades, originalTrades);
    expect(book.$2.txs, originalTxs);
  });

  test('missing or changed ledger leg is unavailable, never zero', () {
    final book = example1();
    final id = book.$1.trades.last.legs.first.txId;
    for (final txs in [
      book.$2.txs.where((t) => t.id != id).toList(),
      book.$2.txs.map((t) => t.id == id ? t.copyWith(amount: 1) : t).toList(),
    ]) {
      expect(
        UnitRealisedReport.of(book.$1, book.$2.copyWith(txs: txs), 'x'),
        isA<UnitRealisedUnavailable>(),
      );
    }
  });

  test(
    'oversold, duplicate ordering and malformed quantity return unavailable',
    () {
      final book = example1();
      final trades = book.$1.trades;
      for (final invalid in [
        [trades.first, trades.last.copyWith(quantity: '100')],
        [
          trades.first,
          trades[1].copyWith(at: trades.first.at, seq: trades.first.seq),
          trades.last,
        ],
        [trades.first.copyWith(quantity: 'bad'), ...trades.skip(1)],
      ]) {
        expect(
          UnitRealisedReport.of(
            book.$1.copyWith(trades: invalid),
            book.$2,
            'x',
          ),
          isA<UnitRealisedUnavailable>(),
        );
      }
    },
  );

  test('amount-only or absent investment unavailable; valid empty unit holding ready', () {
    final f = Fixture();
    expect(
      UnitRealisedReport.of(f.empty, f.data, 'f'),
      isA<UnitRealisedUnavailable>(),
    );
    expect(
      UnitRealisedReport.of(f.empty, f.data, 'absent'),
      isA<UnitRealisedUnavailable>(),
    );
    expect(report(f.initial).sales, isEmpty);
    expect(report(f.initial).openLots, isEmpty);
  });

  test('fractional unit fund allocations keep exact quantities and residual charges', () {
    final f = Fixture();
    final instrument = Fixture.stock.copyWith(kind: AssetKind.mf);
    var book = (f.empty.copyWith(instruments: [instrument]), f.data);
    book = f.trade(
      book,
      Fixture.units(TradeSide.buy, 1, '1.23456789', '100', fee: 5),
    );
    book = f.trade(
      book,
      Fixture.units(TradeSide.sell, 2, '0.12345678', '110', fee: 1),
    );
    final result = report(book);
    expect(result.sales.single.quantity, ExactDecimal.parse('0.12345678'));
    expect(result.openLots.single.quantity, ExactDecimal.parse('1.11111111'));
    expect(
      result.sales.single.buyChargesPaise + result.openLots.single.chargesPaise,
      5,
    );
  });

  test(
    'a report never hides damage on a different holding as a complete total',
    () {
      final book = example1();
      final damaged = book.$1.copyWith(
        trades: [
          ...book.$1.trades,
          book.$1.trades.first.copyWith(instrumentId: 'missing'),
        ],
      );
      expect(
        UnitRealisedReport.of(damaged, book.$2, 'x'),
        isA<UnitRealisedUnavailable>(),
      );
    },
  );

  test('derived lists and entry identity sets cannot be changed', () {
    final result = report(example1());
    expect(result.sales.clear, throwsUnsupportedError);
    expect(result.writeOffs.clear, throwsUnsupportedError);
    expect(result.openLots.clear, throwsUnsupportedError);
    expect(() => result.sales.single.lots.clear(), throwsUnsupportedError);
    expect(() => result.sales.single.entryIds.clear(), throwsUnsupportedError);
  });
}
