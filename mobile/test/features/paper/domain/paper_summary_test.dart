// F2: practice portfolio period summary (PLAN §6.4, F4 source). All data synthetic; virtual money in paise.
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/core/utils/dates.dart';
import 'package:orbit/core/utils/exact_decimal.dart';
import 'package:orbit/features/paper/domain/paper_engine.dart';
import 'package:orbit/features/paper/domain/paper_model.dart';
import 'package:orbit/features/paper/domain/paper_summary.dart';
import 'package:orbit/features/trading/domain/engine/contract.dart';
import 'package:orbit/features/trading/domain/engine/fill.dart';

ExactDecimal d(String s) => ExactDecimal.parse(s);
int at(int day, [int hour = 10]) => DateTime(2026, 11, day, hour).millisecondsSinceEpoch;
LocalDate day(int d) => LocalDate(2026, 11, d);

final tcs = Contract.equity('TCS');
final infy = Contract.equity('INFY');

PaperPortfolio portfolio(String id, String name, {bool archived = false, int created = 1}) => PaperPortfolio(
  id: id,
  name: name,
  kind: PaperPortfolioKind.investing,
  startingCashPaise: 10000000,
  defaultMarginPercent: d('20'),
  createdAt: at(created, 9),
  archived: archived,
);

PaperOrderRecord order(String pid, String id, Contract c, Side side, String qty, String price, int time, int charges) =>
    PaperOrderRecord(
      portfolioId: pid,
      fill: Fill(
        id: id,
        contract: c,
        product: Product.carry,
        side: side,
        at: time,
        quantity: d(qty),
        price: d(price),
        charges: Charges(charges),
      ),
    );

void main() {
  final snapshot = PaperCodec.build([
    portfolio('p1', 'Swing practice'),
    order('p1', 'o1', tcs, Side.buy, '10', '4000', at(3), 100),
    order('p1', 'o2', tcs, Side.sell, '10', '4100', at(12), 120),
    order('p1', 'o3', infy, Side.buy, '5', '1500', at(14), 50),
    PaperMark(portfolioId: 'p1', contractKey: infy.key, price: d('1600'), at: at(15)),
    portfolio('p0', 'Archived', archived: true),
    portfolio('p2', 'Later', created: 20),
  ]);

  test('a period shows closes, charges, trades, end cash and unrealised at typed prices', () {
    final items = PaperSummary.forPeriod(snapshot, day(10), day(16));
    expect(items.map((i) => i.id), ['p1']);
    final r = items.single as PaperPeriodRow;
    expect(r.name, 'Swing practice');
    expect(r.realisedGrossPaise, 100000);
    expect(r.realisedChargesPaise, 220);
    expect(r.netRealisedPaise, 99780);
    expect(r.chargesPaise, 170);
    expect(r.tradeCount, 2);
    expect(r.cashPaise, 10000000 - 4000100 + 4099880 - 750050);
    expect(r.unrealisedPaise, 50000);
    expect(r.pricesAt, at(15));
  });

  test('an earlier period stops at its end: later orders and prices are not used', () {
    final r = PaperSummary.forPeriod(snapshot, day(1), day(9)).single as PaperPeriodRow;
    expect(r.realisedGrossPaise, 0);
    expect(r.realisedChargesPaise, 0);
    expect(r.chargesPaise, 100);
    expect(r.tradeCount, 1);
    expect(r.cashPaise, 5999900);
    expect(r.unrealisedPaise, isNull, reason: 'no TCS price was typed');
    expect(r.pricesAt, isNull);
  });

  test('a price typed after the period end is unknown, not zero', () {
    final r = PaperSummary.forPeriod(snapshot, day(10), day(14)).single as PaperPeriodRow;
    expect(r.tradeCount, 2);
    expect(r.unrealisedPaise, isNull);
  });

  test('no open position gives zero unrealised; empty data gives no rows; bad range throws', () {
    final closed = PaperCodec.build([
      portfolio('p1', 'Closed'),
      order('p1', 'o1', tcs, Side.buy, '1', '100', at(3), 0),
      order('p1', 'o2', tcs, Side.sell, '1', '90', at(4), 0),
    ]);
    final r = PaperSummary.forPeriod(closed, day(1), day(30)).single as PaperPeriodRow;
    expect(r.realisedGrossPaise, -1000);
    expect(r.unrealisedPaise, 0);
    expect(r.pricesAt, isNull);
    expect(PaperSummary.forPeriod(PaperSnapshot.empty, day(1), day(30)), isEmpty);
    expect(() => PaperSummary.forPeriod(snapshot, day(5), day(4)), throwsArgumentError);
  });
}
