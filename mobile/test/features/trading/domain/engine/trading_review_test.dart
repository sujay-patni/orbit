// F2 phase A: review metrics on a fixed synthetic set. Money in paise.
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/core/utils/dates.dart';
import 'package:orbit/core/utils/exact_decimal.dart';
import 'package:orbit/features/trading/domain/engine/contract.dart';
import 'package:orbit/features/trading/domain/engine/fill.dart';
import 'package:orbit/features/trading/domain/engine/position_matcher.dart';
import 'package:orbit/features/trading/domain/engine/trading_review.dart';

ExactDecimal d(String s) => ExactDecimal.parse(s);
int at(int day, int hour) => DateTime(2026, 11, day, hour).millisecondsSinceEpoch;

/// One intraday round trip of 1 unit on [day]: buy at 100, sell at [sell] (rupees), no charges unless given.
List<Fill> trip(String id, int day, String sell, {String symbol = 'RELIANCE', int charges = 0}) => [
  Fill(
    id: '$id-b',
    contract: Contract.equity(symbol),
    product: Product.intraday,
    side: Side.buy,
    at: at(day, 10),
    quantity: d('1'),
    price: d('100'),
    charges: Charges(charges),
  ),
  Fill(
    id: '$id-s',
    contract: Contract.equity(symbol),
    product: Product.intraday,
    side: Side.sell,
    at: at(day, 11),
    quantity: d('1'),
    price: d(sell),
  ),
];

void main() {
  // Nets in order: +1000, -500, -300, 0, -100, +2000 (paise).
  final fills = [
    ...trip('t1', 2, '110'),
    ...trip('t2', 3, '95'),
    ...trip('t3', 4, '97'),
    ...trip('t4', 5, '100'),
    ...trip('t5', 6, '99'),
    ...trip('t6', 7, '120'),
  ];
  final positions = (PositionMatcher.match(fills) as MatchOk).positions;
  final tags = {
    't1-b': {'breakout'},
    't2-b': {'revenge trade', 'news'},
    't6-b': {'breakout'},
  };

  test('metrics over the whole set', () {
    final r = TradingReview.report(positions, from: LocalDate(2026, 11, 1), to: LocalDate(2026, 11, 30));
    final m = r.all;
    expect(m.trades, 6);
    expect(m.wins, 2);
    expect(m.losses, 3);
    expect(m.breakeven, 1);
    expect(m.netPaise, 2100);
    expect(m.winTotalPaise, 3000);
    expect(m.lossTotalPaise, -900);
    expect(m.averageWinPaise, 1500);
    expect(m.averageLossPaise, -300);
    expect(m.profitFactor, d('3.33'));
    expect(m.winRatePercent, d('33.3'));
    expect(m.largestWinPaise, 2000);
    expect(m.largestLossPaise, -500);
    // -500, -300, (break-even does not end the run), -100.
    expect(m.worstLosingRun, 3);
    expect(m.worstLosingRunPaise, -900);
    expect(r.byKind.keys, [TradeKind.intraday]);
  });

  test('period is by close day, both ends inclusive', () {
    final r = TradingReview.report(positions, from: LocalDate(2026, 11, 3), to: LocalDate(2026, 11, 4));
    expect(r.all.trades, 2);
    expect(r.all.netPaise, -800);
    expect(r.all.profitFactor, d('0.00'));
    expect(r.all.averageWinPaise, isNull);
  });

  test('by tag; untagged positions are only in the total', () {
    final r = TradingReview.report(
      positions,
      from: LocalDate(2026, 11, 1),
      to: LocalDate(2026, 11, 30),
      tagsOf: (p) => tags[p.id] ?? const {},
    );
    expect(r.byTag.keys, ['breakout', 'news', 'revenge trade']);
    expect(r.byTag['breakout']!.netPaise, 3000);
    expect(r.byTag['news']!.losses, 1);
  });

  test('charges and the where filter', () {
    final charged = (PositionMatcher.match([
      ...trip('a', 2, '110', charges: 50),
      ...trip('b', 2, '110', symbol: 'TCS'),
    ]) as MatchOk).positions;
    final r = TradingReview.report(
      charged,
      from: LocalDate(2026, 11, 1),
      to: LocalDate(2026, 11, 30),
      where: (p) => p.contract.symbol == 'RELIANCE',
    );
    expect(r.all.trades, 1);
    expect(r.all.grossPaise, 1000);
    expect(r.all.chargesPaise, 50);
    expect(r.all.netPaise, 950);
  });

  test('same timestamp closes follow execution sequence rather than opening order', () {
    final losingA = trip('loss-a', 2, '90', symbol: 'AAA');
    final losingB = trip('loss-b', 2, '90', symbol: 'BBB');
    final winning = trip('win', 2, '110', symbol: 'CCC');
    final matched = PositionMatcher.match([
      losingA.first.copyWith(seq: 0),
      losingB.first.copyWith(seq: 1),
      winning.first.copyWith(seq: 2),
      losingA.last.copyWith(seq: 0),
      losingB.last.copyWith(seq: 2),
      winning.last.copyWith(seq: 1),
    ]) as MatchOk;
    expect(matched.positions.map((p) => p.id), ['loss-a-b', 'loss-b-b', 'win-b']);
    expect(matched.closes.map((c) => c.closeFillId), ['loss-a-s', 'win-s', 'loss-b-s']);
    expect(matched.closes.map((c) => c.closedSeq), [0, 1, 2]);
    expect(matched.positions.map((p) => p.closedSeq), [0, 2, 1]);
    final report = TradingReview.report(
      matched.positions.reversed,
      from: LocalDate(2026, 11, 1),
      to: LocalDate(2026, 11, 30),
      tagsOf: (_) => {'all'},
    );
    expect(report.all.worstLosingRun, 1);
    expect(report.all.worstLosingRunPaise, -1000);
    expect(report.byKind[TradeKind.intraday]!.worstLosingRun, 1);
    expect(report.byTag['all']!.worstLosingRun, 1);
  });

  test('empty period', () {
    final r = TradingReview.report(positions, from: LocalDate(2026, 12, 1), to: LocalDate(2026, 12, 31));
    expect(r.all.trades, 0);
    expect(r.all.winRatePercent, isNull);
    expect(r.all.profitFactor, isNull);
    expect(r.byKind, isEmpty);
  });

  test('open positions are not reviewed; charges paid counts fills by day', () {
    final open = [...trip('a', 2, '110', charges: 70).take(1)];
    final ps = (PositionMatcher.match(open) as MatchOk).positions;
    expect(TradingReview.report(ps, from: LocalDate(2026, 11, 1), to: LocalDate(2026, 11, 30)).all.trades, 0);
    expect(TradingReview.chargesPaid(open, from: LocalDate(2026, 11, 2), to: LocalDate(2026, 11, 2)), 70);
    expect(TradingReview.chargesPaid(open, from: LocalDate(2026, 11, 3), to: LocalDate(2026, 11, 30)), 0);
  });
}
