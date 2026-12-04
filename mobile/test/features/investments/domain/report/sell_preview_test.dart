import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/core/utils/dates.dart';
import 'package:orbit/core/utils/exact_decimal.dart';
import 'package:orbit/features/investments/domain/investment_model.dart';
import 'package:orbit/features/investments/domain/report/sell_preview.dart';

import '../../fixture.dart';

int day(String value) => LocalDate.parse(value).startOfDayEpochMs;

Book buys() => Fixture().run([
  Fixture.units(TradeSide.buy, day('2025-06-10'), '10', '1000', fee: 2000),
  Fixture.units(TradeSide.buy, day('2026-01-15'), '10', '1200', fee: 2400),
]);

SellPreview preview(
  Book book, {
  String on = '2026-08-20',
  String quantity = '15',
  int value = 2250000,
  int charges = 3000,
  String instrument = 'x',
}) => SellPreview.of(
  book.$1,
  book.$2,
  instrument,
  soldOn: LocalDate.parse(on),
  quantity: ExactDecimal.parse(quantity),
  saleValuePaise: value,
  sellChargesPaise: charges,
);

void main() {
  test('E1 preview: oldest lots first, held days, charge shares, nets', () {
    final book = buys();
    final result = preview(book) as SellPreviewReady;
    expect(result.lots.map((l) => l.buyTradeId), book.$1.trades.map((t) => t.id));
    expect(result.lots.map((l) => l.boughtOn.toString()), ['2025-06-10', '2026-01-15']);
    expect(result.lots.map((l) => l.daysHeld), [436, 217]);
    expect(result.lots.map((l) => l.quantity.toPlainString()), ['10', '5']);
    expect(result.lots.map((l) => l.saleValuePaise), [1500000, 750000]);
    expect(result.lots.map((l) => l.costPaise), [1000000, 600000]);
    expect(result.grossPaise, 650000);
    expect(result.buyChargesPaise, 3200);
    expect(result.sellChargesPaise, 3000);
    expect(result.netPaise, 643800);
  });

  test('preview leaves the snapshot and ledger unchanged', () {
    final book = buys();
    final trades = List.of(book.$1.trades);
    final txs = List.of(book.$2.txs);
    preview(book);
    expect(book.$1.trades, trades);
    expect(book.$2.txs, txs);
  });

  test('odd paise are conserved across lots', () {
    final result = preview(buys(), quantity: '15', value: 100001, charges: 7) as SellPreviewReady;
    expect(result.saleValuePaise, 100001);
    expect(result.sellChargesPaise, 7);
  });

  test('a backdated preview only sees lots bought by that date', () {
    final result = preview(buys(), on: '2025-12-31', quantity: '11');
    expect(result, isA<SellPreviewUnavailable>());
    expect((result as SellPreviewUnavailable).availableQuantity, ExactDecimal.fromInt(10));
  });

  test('a preview that would break a later recorded sale is unavailable', () {
    final book = Fixture().run([
      Fixture.units(TradeSide.buy, day('2025-06-10'), '10', '1000'),
      Fixture.units(TradeSide.sell, day('2026-02-01'), '10', '1100'),
    ]);
    final result = preview(book, on: '2025-12-01', quantity: '5', value: 500000, charges: 0);
    expect(result, isA<SellPreviewUnavailable>());
    expect((result as SellPreviewUnavailable).availableQuantity, isNull);
  });

  test('same-day preview follows the saved trades of that day', () {
    final book = Fixture().run([
      Fixture.units(TradeSide.buy, day('2026-03-01'), '4', '100'),
    ]);
    final result = preview(book, on: '2026-03-01', quantity: '4', value: 40000, charges: 0) as SellPreviewReady;
    expect(result.lots.single.daysHeld, 0);
    expect(result.grossPaise, 0);
  });

  test('invalid inputs and unknown instruments are unavailable, never zero', () {
    expect(preview(buys(), quantity: '0'), isA<SellPreviewUnavailable>());
    expect(preview(buys(), value: -1), isA<SellPreviewUnavailable>());
    expect(preview(buys(), instrument: 'missing'), isA<SellPreviewUnavailable>());
  });
}
