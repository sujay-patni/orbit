// F2 phase A: paper charge estimates. All data synthetic; money in paise.
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/core/utils/dates.dart';
import 'package:orbit/core/utils/exact_decimal.dart';
import 'package:orbit/features/trading/domain/engine/charge_table.dart';
import 'package:orbit/features/trading/domain/engine/contract.dart';
import 'package:orbit/features/trading/domain/engine/fill.dart';
import 'package:orbit/features/trading/domain/engine/position_matcher.dart';

ExactDecimal d(String s) => ExactDecimal.parse(s);
// Old-rate examples trade in February 2026, before the 1 March 2026 NSE charge and 1 April 2026 STT changes.
int at(int day, {int month = 2}) => DateTime(2026, month, day, 10).millisecondsSinceEpoch;

Fill f(Contract c, Product product, Side side, String qty, String price, {int? when}) =>
    Fill(id: 'x', contract: c, product: product, side: side, at: when ?? at(10), quantity: d(qty), price: d(price));

void main() {
  final table = ChargeTable.defaults();
  final fut = Contract.future('NIFTY', LocalDate(2026, 2, 25), lotSize: 75);
  final ce = Contract.option('NIFTY', LocalDate(2026, 2, 25), d('25000'), OptionType.ce, lotSize: 75);

  test('Example C: short futures sell and buy back', () {
    final sell = table.estimate(f(fut, Product.carry, Side.sell, '75', '25100'));
    expect(sell.parts, {
      ChargePart.brokerage: 2000,
      ChargePart.stt: 37650,
      ChargePart.exchange: 3257,
      ChargePart.sebi: 188,
      ChargePart.gst: 980,
    });
    expect(sell.total, 44075);
    final buy = table.estimate(f(fut, Product.carry, Side.buy, '75', '25000'));
    expect(buy.parts, {
      ChargePart.brokerage: 2000,
      ChargePart.exchange: 3244,
      ChargePart.sebi: 188,
      ChargePart.stamp: 3750,
      ChargePart.gst: 978,
    });
  });

  test('equity brokerage is 0.1% between ₹5 and ₹20', () {
    // ₹1,000 order → 0.1% = ₹1 → floor ₹5.
    expect(
      table.estimate(f(Contract.equity('TCS'), Product.intraday, Side.buy, '1', '1000')).parts[ChargePart.brokerage],
      500,
    );
    // ₹10,000 → ₹10.
    expect(
      table.estimate(f(Contract.equity('TCS'), Product.intraday, Side.buy, '10', '1000')).parts[ChargePart.brokerage],
      1000,
    );
    // ₹2,50,000 → capped ₹20.
    expect(
      table
          .estimate(f(Contract.equity('RELIANCE'), Product.intraday, Side.buy, '100', '2500'))
          .parts[ChargePart.brokerage],
      2000,
    );
  });

  test('Example D: delivery buy pays STT and stamp; intraday buy pays no STT', () {
    final delivery = table.estimate(f(Contract.equity('TCS'), Product.carry, Side.buy, '20', '3900'));
    // ₹78,000: STT 0.1% = ₹78, stamp 0.015% = ₹11.70.
    expect(delivery.parts[ChargePart.stt], 7800);
    expect(delivery.parts[ChargePart.stamp], 1170);
    final intraday = table.estimate(f(Contract.equity('TCS'), Product.intraday, Side.buy, '20', '3900'));
    expect(intraday.parts.containsKey(ChargePart.stt), isFalse);
    final intradaySell = table.estimate(f(Contract.equity('TCS'), Product.intraday, Side.sell, '20', '3900'));
    expect(intradaySell.parts[ChargePart.stt], 1950);
    expect(intradaySell.parts.containsKey(ChargePart.stamp), isFalse);
  });

  test('options: STT on premium sold; expiry settlements', () {
    final sell = table.estimate(f(ce, Product.carry, Side.sell, '75', '150'));
    expect(sell.parts[ChargePart.stt], 1125); // ₹11,250 × 0.1%
    final open = PositionMatcher.match([f(ce, Product.carry, Side.buy, '75', '80')]) as MatchOk;
    final worthless = PositionMatcher.expiryFill(open.positions.single, d('0'), id: 'e', at: at(25));
    expect(table.estimate(worthless), Charges.none);
    final exercised = PositionMatcher.expiryFill(open.positions.single, d('100'), id: 'e', at: at(25));
    // ₹7,500 settlement × 0.125% = ₹9.375 → ₹9.38. No brokerage on settlement.
    expect(table.estimate(exercised).parts, {ChargePart.stt: 938});
  });

  test('schedules are dated', () {
    final first = table.schedules.first;
    final rates = first.rates;
    final later = ChargeSchedule(from: LocalDate(2026, 11, 1), label: 'test', gstPercent: d('18'), rates: {...rates});
    final dated = ChargeTable([first, later]);
    expect(dated.scheduleOn(LocalDate(2026, 10, 31)).from, LocalDate(2024, 10, 1));
    expect(dated.scheduleOn(LocalDate(2026, 11, 1)).label, 'test');
    expect(dated.scheduleOn(LocalDate(2020, 1, 1)).from, LocalDate(2024, 10, 1));
    expect(() => ChargeTable([later, later]), throwsArgumentError);
    expect(() => ChargeTable([]), throwsArgumentError);
    expect(
      () => ChargeSchedule(from: LocalDate(2026, 1, 1), label: 'x', gstPercent: d('18'), rates: {}),
      throwsArgumentError,
    );
  });

  group('dated STT: 1 April 2026 change (owner decision 17 Nov 2026)', () {
    int ist(int y, int m, int day, int h, int min) => DateTime(y, m, day, h, min).millisecondsSinceEpoch;
    final aprFut = Contract.future('NIFTY', LocalDate(2026, 4, 30), lotSize: 75);
    final aprCe = Contract.option('NIFTY', LocalDate(2026, 4, 30), d('25000'), OptionType.ce, lotSize: 75);
    final lastOld = ist(2026, 3, 31, 23, 59);
    final firstNew = ist(2026, 4, 1, 0, 0);

    test('defaults carry three schedules, picked by trade date', () {
      expect(table.schedules.map((s) => s.from), [
        LocalDate(2024, 10, 1),
        LocalDate(2026, 3, 1),
        LocalDate(2026, 4, 1),
      ]);
      expect(table.scheduleOn(LocalDate(2026, 2, 28)).from, LocalDate(2024, 10, 1));
      expect(table.scheduleOn(LocalDate(2026, 3, 31)).from, LocalDate(2026, 3, 1));
      expect(table.scheduleOn(LocalDate(2026, 4, 1)).from, LocalDate(2026, 4, 1));
      expect(table.scheduleOn(LocalDate(2026, 11, 17)).from, LocalDate(2026, 4, 1));
    });

    test('futures sell: 0.02% up to 31 Mar, 0.05% from 1 Apr (boundary day included)', () {
      // ₹18,82,500 sold.
      int stt(int when) =>
          table.estimate(f(aprFut, Product.carry, Side.sell, '75', '25100', when: when)).parts[ChargePart.stt]!;
      expect(stt(lastOld), 37650); // × 0.02%
      expect(stt(firstNew), 94125); // × 0.05%
      expect(stt(ist(2026, 4, 1, 15, 29)), 94125);
      expect(stt(at(10, month: 11)), 94125);
      // Only STT moves: the rest of the sell is unchanged.
      final before = table.estimate(f(aprFut, Product.carry, Side.sell, '75', '25100', when: lastOld)).parts;
      final after = table.estimate(f(aprFut, Product.carry, Side.sell, '75', '25100', when: firstNew)).parts;
      expect({...after}..remove(ChargePart.stt), {...before}..remove(ChargePart.stt));
    });

    test('options: premium sold 0.1% → 0.15%; exercise 0.125% → 0.15%', () {
      // ₹11,250 premium sold: ₹11.25 → ₹16.875 (rounds to ₹16.88).
      expect(
        table.estimate(f(aprCe, Product.carry, Side.sell, '75', '150', when: lastOld)).parts[ChargePart.stt],
        1125,
      );
      expect(
        table.estimate(f(aprCe, Product.carry, Side.sell, '75', '150', when: firstNew)).parts[ChargePart.stt],
        1688,
      );
      final open = PositionMatcher.match([f(aprCe, Product.carry, Side.buy, '75', '80', when: firstNew)]) as MatchOk;
      final exercised = PositionMatcher.expiryFill(
        open.positions.single,
        d('100'),
        id: 'e',
        at: ist(2026, 4, 30, 15, 30),
      );
      // ₹7,500 settlement × 0.15% = ₹11.25.
      expect(table.estimate(exercised).parts, {ChargePart.stt: 1125});
      // Bought before the change, exercised at an expiry before it: old 0.125%.
      final oldOpen = PositionMatcher.match([f(ce, Product.carry, Side.buy, '75', '80')]) as MatchOk;
      final oldEx = PositionMatcher.expiryFill(oldOpen.positions.single, d('100'), id: 'e', at: at(25));
      expect(table.estimate(oldEx).parts, {ChargePart.stt: 938});
    });

    test('delivery and intraday STT are the same on both sides of the change', () {
      for (final when in [lastOld, firstNew]) {
        expect(
          table
              .estimate(f(Contract.equity('TCS'), Product.carry, Side.buy, '20', '3900', when: when))
              .parts[ChargePart.stt],
          7800,
        );
        expect(
          table
              .estimate(f(Contract.equity('TCS'), Product.intraday, Side.sell, '20', '3900', when: when))
              .parts[ChargePart.stt],
          1950,
        );
      }
    });
  });

  group('NSE transaction charges: 1 March 2026 change (NSE/FA/73061)', () {
    int ist(int y, int m, int day, int h, int min) => DateTime(y, m, day, h, min).millisecondsSinceEpoch;
    final marFut = Contract.future('NIFTY', LocalDate(2026, 3, 26), lotSize: 75);
    final marCe = Contract.option('NIFTY', LocalDate(2026, 3, 26), d('25000'), OptionType.ce, lotSize: 75);
    final lastOld = ist(2026, 2, 28, 23, 59);
    final firstNew = ist(2026, 3, 1, 0, 0);
    Map<ChargePart, int> parts(Contract c, Product p, Side side, String qty, String price, int when) =>
        table.estimate(f(c, p, side, qty, price, when: when)).parts;

    test('equity ₹297 → ₹306.99 per crore (₹78,000 order: ₹2.32 → ₹2.39)', () {
      for (final product in [Product.carry, Product.intraday]) {
        expect(parts(Contract.equity('TCS'), product, Side.buy, '20', '3900', lastOld)[ChargePart.exchange], 232);
        expect(parts(Contract.equity('TCS'), product, Side.buy, '20', '3900', firstNew)[ChargePart.exchange], 239);
      }
    });

    test('futures ₹173 → ₹182.99 per crore; STT unchanged until 1 April', () {
      final before = parts(marFut, Product.carry, Side.sell, '75', '25100', lastOld);
      final after = parts(marFut, Product.carry, Side.sell, '75', '25100', firstNew);
      expect(before[ChargePart.exchange], 3257);
      expect(after[ChargePart.exchange], 3445);
      expect(after[ChargePart.stt], before[ChargePart.stt]);
      expect(after[ChargePart.stt], 37650);
      expect(
        parts(marFut, Product.carry, Side.sell, '75', '25100', ist(2026, 3, 1, 15, 29))[ChargePart.exchange],
        3445,
      );
      // The 1 April row keeps the new NSE charge.
      expect(parts(marFut, Product.carry, Side.sell, '75', '25100', ist(2026, 4, 1, 10, 0))[ChargePart.exchange], 3445);
    });

    test('options premium ₹3,503 → ₹3,552.99 per crore (₹11,250 premium: ₹3.94 → ₹4.00)', () {
      expect(parts(marCe, Product.carry, Side.buy, '75', '150', lastOld)[ChargePart.exchange], 394);
      expect(parts(marCe, Product.carry, Side.buy, '75', '150', firstNew)[ChargePart.exchange], 400);
    });
  });

  test('percentOf rounds half up', () {
    expect(ChargeTable.percentOf(18825, d('0.0001')), 0);
    expect(ChargeTable.percentOf(5000, d('0.01')), 1); // 0.5 → 1
    expect(ChargeTable.percentOf(0, d('18')), 0);
  });
}
