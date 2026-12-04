// Ported from InvestmentEngineTest.kt. All data synthetic; money in paise.
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/core/utils/exact_decimal.dart';
import 'package:orbit/features/investments/domain/amount_pool.dart';
import 'package:orbit/features/investments/domain/fifo.dart';
import 'package:orbit/features/investments/domain/investment_decimal.dart';
import 'package:orbit/features/investments/domain/posting.dart';
import 'package:orbit/shared/ledger/domain/models.dart';

void main() {
  ExactDecimal d(String s) => ExactDecimal.parse(s);
  void decimal(ExactDecimal? actual, String expected) => expect(actual?.compareTo(d(expected)), 0);

  test('plan example FIFO sale preserves cost and cash legs', () {
    final book = Fifo.replay([
      FifoBuy('b1', 1, 0, d('10'), 100000, 500),
      FifoBuy('b2', 2, 0, d('10'), 200000),
      FifoSell('s1', 3, 0, d('10')),
    ]) as FifoOk;
    final sale = book.sales.single;
    expect(sale.costPaise, 100000);
    expect(sale.allocations.single.buyTradeId, 'b1');
    decimal(book.quantity, '10');
    expect(book.costPaise, 200000);
    decimal(Fifo.averagePrice(book), '200');
    final sell = Posting.sell(
      'stocks',
      'wallet',
      300000,
      sale.costPaise,
      const ChargesAmount(1000),
    ) as PostingOk;
    expect(sell.legs.map((l) => l.role), [
      PostingRole.sale,
      PostingRole.realisedGain,
      PostingRole.sellCharges,
    ]);
    expect(
      sell.legs.firstWhere((l) => l.role == PostingRole.realisedGain).amountPaise,
      200000,
    );
    expect(Posting.effectOn(sell.legs, 'wallet'), 299000);
    expect(Posting.effectOn(sell.legs, 'stocks'), -100000);
  });

  test('buy charges remain an expense outside holding cost', () {
    final buy = Posting.buy(
      'wallet',
      'stocks',
      100000,
      const ChargesAmount(500),
    ) as PostingOk;
    expect(Posting.effectOn(buy.legs, 'wallet'), -100500);
    expect(Posting.effectOn(buy.legs, 'stocks'), 100000);
    expect(
      buy.legs.singleWhere((l) => l.role == PostingRole.buyCharges).type,
      TxType.expense,
    );
  });

  test('actual cash derives charges', () {
    expect(
      (Posting.buy(
        'wallet',
        'stocks',
        100000,
        const ChargesActualCash(100500),
      ) as PostingOk).chargesPaise,
      500,
    );
    expect(
      (Posting.sell(
        'stocks',
        'wallet',
        300000,
        100000,
        const ChargesActualCash(299000),
      ) as PostingOk).chargesPaise,
      1000,
    );
  });

  test('negative derived charges are rejected', () {
    expect(
      Posting.buy('wallet', 'stocks', 100000, const ChargesActualCash(99000)),
      isA<PostingInvalid>(),
    );
    expect(
      Posting.sell(
        'stocks',
        'wallet',
        100000,
        50000,
        const ChargesActualCash(100001),
      ),
      isA<PostingInvalid>(),
    );
  });

  test('loss and zero PnL produce the original ledger legs', () {
    final loss = Posting.sell(
      'stocks',
      'wallet',
      80000,
      100000,
      const ChargesAmount(0),
    ) as PostingOk;
    expect(loss.legs.map((l) => l.role), [
      PostingRole.sale,
      PostingRole.realisedLoss,
    ]);
    expect(Posting.effectOn(loss.legs, 'stocks'), -100000);
    final flat = Posting.sell(
      'stocks',
      'wallet',
      100000,
      100000,
      const ChargesAmount(0),
    ) as PostingOk;
    expect(flat.legs.map((l) => l.role), [PostingRole.sale]);
  });

  test('same account is rejected', () {
    expect(
      Posting.buy('stocks', 'stocks', 1, const ChargesAmount(0)),
      isA<PostingInvalid>(),
    );
  });

  test('partial sale spans lots in FIFO order', () {
    final book = Fifo.replay([
      FifoBuy('b1', 1, 0, d('10'), 100000),
      FifoBuy('b2', 2, 0, d('10'), 200000),
      FifoSell('s1', 3, 0, d('15')),
    ]) as FifoOk;
    expect(book.sales.single.allocations.map((a) => a.buyTradeId), [
      'b1',
      'b2',
    ]);
    expect(book.sales.single.costPaise, 200000);
    expect(book.costPaise, 100000);
    decimal(book.quantity, '5');
  });

  test('same timestamp uses sequence', () {
    final book = Fifo.replay([
      FifoBuy('later', 5, 2, d('1'), 20000),
      FifoBuy('first', 5, 1, d('1'), 10000),
      FifoSell('s', 6, 0, d('1')),
    ]) as FifoOk;
    expect(book.sales.single.allocations.single.buyTradeId, 'first');
  });

  test('duplicate order key is rejected', () {
    expect(
      Fifo.replay([
        FifoBuy('a', 1, 0, d('1'), 1),
        FifoBuy('b', 1, 0, d('1'), 1),
      ]),
      isA<FifoInvalid>(),
    );
  });

  test('oversell reports the available quantity', () {
    final result = Fifo.replay([
      FifoBuy('b', 1, 0, d('5'), 500),
      FifoSell('s', 2, 0, d('6')),
    ]) as FifoOversold;
    expect(result.sellTradeId, 's');
    decimal(result.available, '5');
  });

  test('backdated sale before purchase is blocked', () {
    expect(
      Fifo.replay([
        FifoBuy('b', 10, 0, d('5'), 500),
        FifoSell('s', 9, 0, d('1')),
      ]),
      isA<FifoOversold>(),
    );
  });

  test('full disposal consumes every residual paisa including charges', () {
    final book = Fifo.replay([
      FifoBuy('b', 1, 0, d('3'), 100, 10),
      FifoSell('s1', 2, 0, d('1')),
      FifoSell('s2', 3, 0, d('1')),
      FifoSell('s3', 4, 0, d('1')),
    ]) as FifoOk;
    expect(book.sales.fold(0, (s, sale) => s + sale.costPaise), 100);
    expect(
      book.sales.expand((s) => s.allocations).fold(0, (s, a) => s + a.chargesPaise),
      10,
    );
    expect(book.costPaise, 0);
    expect(book.lots, isEmpty);
    expect(Fifo.averagePrice(book), isNull);
  });

  test('fractional units preserve total purchase cost', () {
    final book = Fifo.replay([
      FifoBuy('b', 1, 0, d('12.345678'), 123457),
      FifoSell('s', 2, 0, d('2.345678')),
    ]) as FifoOk;
    decimal(book.quantity, '10');
    expect(book.costPaise + book.sales.single.costPaise, 123457);
  });

  test('broker average includes charges only when requested', () {
    final book = Fifo.replay([FifoBuy('b', 1, 0, d('10'), 100000, 500)]) as FifoOk;
    decimal(Fifo.averagePrice(book), '100');
    decimal(Fifo.averagePrice(book, includeCharges: true), '100.5');
    expect(book.costPaise, 100000);
  });

  test('decimal input preserves canonical strings and rejects unsupported quantities', () {
    final quantity = InvestmentDecimal.parseQuantity('10.000', wholeOnly: true) as ParsedOk;
    expect(InvestmentDecimal.canonical(quantity.value), '10');
    for (final input in ['0.123456789', '0', '-1', '1e3']) {
      expect(
        InvestmentDecimal.parseQuantity(input, wholeOnly: false),
        isA<ParsedInvalid>(),
        reason: input,
      );
    }
    expect(
      InvestmentDecimal.parseQuantity('1.5', wholeOnly: true),
      isA<ParsedInvalid>(),
    );
    expect(
      InvestmentDecimal.canonical(
        (InvestmentDecimal.parsePrice('1,234.50') as ParsedOk).value,
      ),
      '1234.5',
    );
  });

  test('gross rounds half up', () {
    expect(InvestmentDecimal.grossPaise(d('100'), d('100')), 1000000);
    expect(InvestmentDecimal.grossPaise(d('1'), d('0.005')), 1);
    expect(InvestmentDecimal.grossPaise(d('1'), d('0.0049')), 0);
  });

  test('gross overflow throws', () {
    expect(
      () => InvestmentDecimal.grossPaise(d('100000000000'), d('100000000000')),
      throwsA(isA<ArithmeticException>()),
    );
  });

  test('amount-mode redemption disposes cost from broker PnL', () {
    final result = AmountPool.replay([
      const PoolPurchase('p1', 1, 0, 500000),
      const PoolPurchase('p2', 2, 0, 500000),
      const PoolRedemption('r1', 3, 0, 600000, 100000),
    ]) as PoolOk;
    expect(result.disposed['r1'], 500000);
    expect(result.costPaise, 500000);
  });

  test('amount-mode losses can exhaust the holding', () {
    final result = AmountPool.replay([
      const PoolPurchase('p', 1, 0, 500000),
      const PoolRedemption('r', 2, 0, 400000, -100000),
    ]) as PoolOk;
    expect(result.costPaise, 0);
  });

  test('amount-mode invalid broker PnL is rejected', () {
    for (final redemption in [
      const PoolRedemption('r', 2, 0, 100, 200),
      const PoolRedemption('r', 2, 0, 300, 0),
    ]) {
      expect(
        AmountPool.replay([const PoolPurchase('p', 1, 0, 100), redemption]),
        isA<PoolInvalid>(),
      );
    }
  });
}
