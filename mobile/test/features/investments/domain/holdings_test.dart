// Ported from HoldingsTest.kt, including the investment form's pure amount parsers.
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/core/utils/exact_decimal.dart';
import 'package:orbit/features/investments/domain/holdings.dart';
import 'package:orbit/features/investments/domain/investment_decimal.dart';
import 'package:orbit/features/investments/domain/investment_model.dart';

import '../fixture.dart';

void main() {
  test('investment amount parsing enforces the form rules', () {
    expect(rupeesToPaise('1,234.5'), 123450);
    expect(rupeesToPaise('1.234'), isNull);
    expect(rupeesToPaise('-5'), isNull);
    expect(signedRupeesToPaise('-50'), -5000);
    expect(signedRupeesToPaise('−50'), -5000);
  });
  Trade t(
    String id,
    String instrument,
    TradeSide side,
    int at,
    String? q,
    int gross, {
    int fee = 0,
    int? pnl,
    bool trashed = false,
  }) => Trade(
    id: id,
    instrumentId: instrument,
    side: side,
    at: at,
    seq: 0,
    quantity: q,
    price: q == null ? null : '1',
    grossPaise: gross,
    chargesPaise: fee,
    brokerPnlPaise: pnl,
    cashAccountId: 'wallet',
    legs: [],
    trashed: trashed,
  );
  InvestmentSnapshot snap(List<Trade> trades) => Fixture().empty.copyWith(trades: trades);
  test('FIFO holding and realised gain stay distinct', () {
    final h = Holdings.of(
      snap([
        t('b1', 'x', TradeSide.buy, 1, '10', 100000, fee: 500),
        t('b2', 'x', TradeSide.buy, 2, '10', 200000),
        t('s1', 'x', TradeSide.sell, 3, '10', 300000),
      ]),
    ).singleWhere((h) => h.instrument.id == 'x');
    expect(h.quantity!.compareTo(ExactDecimal.parse('10')), 0);
    expect(h.costPaise, 200000);
    expect(h.realisedPaise, 200000);
    expect(h.average()!.compareTo(ExactDecimal.parse('200')), 0);
    expect(h.open, isTrue);
  });
  test('trashed purchase is ignored and sold-out holding closes', () {
    final h = Holdings.of(
      snap([
        t('b1', 'x', TradeSide.buy, 1, '5', 50000),
        t('s1', 'x', TradeSide.sell, 2, '5', 60000),
        t('b2', 'x', TradeSide.buy, 3, '5', 70000, trashed: true),
      ]),
    ).singleWhere((h) => h.instrument.id == 'x');
    expect(h.open, isFalse);
    expect(h.realisedPaise, 10000);
    expect(h.trades, hasLength(2));
  });
  test('amount-only fund keeps units and average unknown', () {
    final h = Holdings.of(
      snap([
        t('p1', 'f', TradeSide.buy, 1, null, 500000),
        t('r1', 'f', TradeSide.sell, 2, null, 300000, pnl: 50000),
      ]),
    ).singleWhere((h) => h.instrument.id == 'f');
    expect(h.quantity, isNull);
    expect(h.costPaise, 250000);
    expect(h.average(), isNull);
  });
  test('broken history is flagged rather than shown as zero', () {
    final h = Holdings.of(snap([t('s1', 'x', TradeSide.sell, 1, '5', 1000)]))
        .singleWhere((h) => h.instrument.id == 'x');
    expect(h.problem, isNotNull);
  });
}
