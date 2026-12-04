import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/core/utils/dates.dart';
import 'package:orbit/core/utils/exact_decimal.dart';
import 'package:orbit/features/investments/domain/investment_model.dart';
import 'package:orbit/features/investments/domain/report/lot_maturity.dart';

import '../../fixture.dart';

int day(String value) => LocalDate.parse(value).startOfDayEpochMs;

// PLAN E1: buys 10 @ 1000 on 10 Jun 2025 and 10 @ 1200 on 15 Jan 2026, sells 15 on 20 Aug 2026.
Book example1() => Fixture().run([
  Fixture.units(TradeSide.buy, day('2025-06-10'), '10', '1000', fee: 2000),
  Fixture.units(TradeSide.buy, day('2026-01-15'), '10', '1200', fee: 2400),
  Fixture.units(TradeSide.sell, day('2026-08-20'), '15', '1500', fee: 3000),
]);

LotMaturity maturity(
  Book book,
  String asOf, {
  HoldingTerm term = HoldingTerm.months12,
  String instrument = 'x',
}) => LotMaturity.of(
  book.$1,
  book.$2,
  instrument,
  asOf: LocalDate.parse(asOf),
  term: term,
);

void main() {
  test('E1: remaining 5 units turn long-term the day after the anniversary', () {
    final result = maturity(example1(), '2026-11-17') as LotMaturityReady;
    final lot = result.lots.single;
    expect(lot.boughtOn.toString(), '2026-01-15');
    expect(lot.quantity, ExactDecimal.fromInt(5));
    expect(lot.costPaise, 600000);
    expect(lot.buyChargesPaise, 1200);
    expect(lot.longTermFrom.toString(), '2027-01-16');
    expect(lot.isLongTerm, isFalse);
    expect(lot.daysHeld, 306);
    expect(result.shortTermQuantity, ExactDecimal.fromInt(5));
    expect(result.nextToMature, same(lot));
  });

  test('anniversary is still short-term; the next day is long-term', () {
    final book = example1();
    final onAnniversary = maturity(book, '2027-01-15') as LotMaturityReady;
    final dayAfter = maturity(book, '2027-01-16') as LotMaturityReady;
    expect(onAnniversary.lots.single.isLongTerm, isFalse);
    expect(dayAfter.lots.single.isLongTerm, isTrue);
    expect(dayAfter.shortTermQuantity, ExactDecimal.zero);
    expect(dayAfter.nextToMature, isNull);
  });

  test('24-month term and leap-day purchase clamp to month end', () {
    final book = Fixture().run([
      Fixture.units(TradeSide.buy, day('2024-02-29'), '3', '100'),
    ]);
    final twelve = maturity(book, '2025-02-28') as LotMaturityReady;
    expect(twelve.lots.single.longTermFrom.toString(), '2025-03-01');
    expect(twelve.lots.single.isLongTerm, isFalse);
    final twentyFour = maturity(book, '2026-03-01', term: HoldingTerm.months24) as LotMaturityReady;
    expect(twentyFour.lots.single.longTermFrom.toString(), '2026-03-01');
    expect(twentyFour.lots.single.isLongTerm, isTrue);
  });

  test('unknown term reports lots without guessing maturity', () {
    final result = maturity(example1(), '2028-01-01', term: HoldingTerm.unknown) as LotMaturityReady;
    expect(result.lots.single.longTermFrom, isNull);
    expect(result.lots.single.isLongTerm, isNull);
    expect(result.shortTermQuantity, isNull);
    expect(result.nextToMature, isNull);
  });

  test('lots are oldest first; partly sold lot keeps its remaining cost', () {
    final book = Fixture().run([
      Fixture.units(TradeSide.buy, day('2025-01-01'), '4', '100'),
      Fixture.units(TradeSide.buy, day('2025-06-01'), '4', '100'),
      Fixture.units(TradeSide.sell, day('2025-07-01'), '1', '120'),
    ]);
    final result = maturity(book, '2026-01-10') as LotMaturityReady;
    expect(result.lots.map((l) => l.boughtOn.toString()), [
      '2025-01-01',
      '2025-06-01',
    ]);
    expect(result.lots.map((l) => l.quantity.toPlainString()), ['3', '4']);
    expect(result.lots.map((l) => l.costPaise), [30000, 40000]);
    expect(result.lots.map((l) => l.isLongTerm), [true, false]);
    expect(result.shortTermQuantity, ExactDecimal.fromInt(4));
    expect(result.nextToMature!.longTermFrom.toString(), '2026-06-02');
  });

  test('fully sold holding is Ready with no lots', () {
    final book = Fixture().run([
      Fixture.units(TradeSide.buy, day('2025-01-01'), '2', '100'),
      Fixture.units(TradeSide.sell, day('2025-02-01'), '2', '100'),
    ]);
    final result = maturity(book, '2026-01-01') as LotMaturityReady;
    expect(result.lots, isEmpty);
    expect(result.shortTermQuantity, ExactDecimal.zero);
  });

  test('unknown instrument is unavailable, never an empty list', () {
    expect(
      maturity(example1(), '2026-11-17', instrument: 'missing'),
      isA<LotMaturityUnavailable>(),
    );
  });
}
