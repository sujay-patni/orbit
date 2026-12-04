import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/core/utils/dates.dart';
import 'package:orbit/core/utils/exact_decimal.dart';
import 'package:orbit/features/paper/domain/paper_engine.dart';
import 'package:orbit/features/trading/domain/engine/charge_table.dart';
import 'package:orbit/features/trading/domain/engine/contract.dart';
import 'package:orbit/features/trading/domain/engine/fill.dart';
import 'package:orbit/features/trading/domain/engine/position_matcher.dart';

ExactDecimal d(String value) => ExactDecimal.parse(value);
final tcs = Contract.equity('TCS');
final future = Contract.future('NIFTY', LocalDate(2026, 11, 25), lotSize: 75);
final option = Contract.option(
  'NIFTY',
  LocalDate(2026, 11, 25),
  d('25000'),
  OptionType.ce,
  lotSize: 75,
);

Fill fill(
  String id,
  Contract contract,
  Side side,
  String quantity,
  String price,
  int day, {
  int charges = 0,
  Product product = Product.carry,
  int seq = 0,
}) => Fill(
  id: id,
  contract: contract,
  product: product,
  side: side,
  at: DateTime(2026, 11, day, 10).millisecondsSinceEpoch,
  seq: seq,
  quantity: d(quantity),
  price: d(price),
  charges: Charges(charges),
);

PaperResult evaluate(
  List<PaperOrder> orders, {
  int cash = 50000000,
  PaperPortfolioKind kind = PaperPortfolioKind.trading,
  String margin = '20',
}) => PaperEngine.evaluate(
  kind: kind,
  startingCashPaise: cash,
  orders: orders,
  defaultMarginPercent: d(margin),
);
PaperBalance balance(
  List<PaperOrder> orders, {
  int cash = 50000000,
  PaperPortfolioKind kind = PaperPortfolioKind.trading,
  String margin = '20',
}) {
  final result = evaluate(orders, cash: cash, kind: kind, margin: margin);
  expect(
    result,
    isA<PaperBalance>(),
    reason: result is PaperRefused ? result.message : null,
  );
  return result as PaperBalance;
}

void main() {
  test('Example C blocks entered futures margin and settles only profit less charges', () {
    final sell = PaperOrder(
      fill('sell', future, Side.sell, '75', '25100', 10, charges: 5500),
      openingMarginPaise: 15000000,
    );
    final open = balance([sell]);
    expect(open.cashPaise, 49994500);
    expect(open.marginPaise, 15000000);
    expect(open.availablePaise, 34994500);
    expect(open.valueAt({future.key: d('25000')}), 50744500);
    final closed = balance([
      sell,
      PaperOrder(
        fill('buy', future, Side.buy, '75', '25000', 11, charges: 5500),
      ),
    ]);
    expect(closed.cashPaise, 50739000);
    expect(closed.marginPaise, 0);
    expect(closed.availablePaise, closed.cashPaise);
    expect(closed.chargesPaise, 11000);
    expect(closed.matched.closed.single.realisedNetPaise, 739000);
    expect(closed.valueAt({}), closed.cashPaise);
  });

  test('Example D pays delivery consideration and values only at explicitly supplied marks', () {
    final buy = PaperOrder(
      fill('buy', tcs, Side.buy, '20', '3900', 10, charges: 1000),
    );
    final open = balance(
      [buy],
      cash: 100000000,
      kind: PaperPortfolioKind.investing,
    );
    expect(open.cashPaise, 92199000);
    expect(open.marginPaise, 0);
    expect(open.valueAt({}), isNull);
    expect(open.valueAt({tcs.key: d('4100')}), 100399000);
    final closed = balance(
      [
        buy,
        PaperOrder(
          fill('sell', tcs, Side.sell, '20', '4100', 11, charges: 1000),
        ),
      ],
      cash: 100000000,
      kind: PaperPortfolioKind.investing,
    );
    expect(closed.cashPaise, 100398000);
    expect(closed.matched.closed.single.realisedGrossPaise, 400000);
  });

  test('mark valuation preserves per-lot paisa rounding', () {
    final state = balance(
      [
        PaperOrder(fill('a', tcs, Side.buy, '1', '0.005', 10)),
        PaperOrder(fill('b', tcs, Side.buy, '1', '0.005', 11)),
      ],
      cash: 10,
      kind: PaperPortfolioKind.investing,
    );
    expect(state.cashPaise, 8);
    expect(state.valueAt({tcs.key: d('0.005')}), 10);
    expect(state.matched.open.single.unrealisedGrossPaise(d('0.005')), 0);
  });

  test('estimated charges can be overridden without changing the estimate', () {
    final raw = fill('buy', future, Side.buy, '75', '25000', 10);
    final estimated = PaperOrder.estimate(raw, ChargeTable.defaults());
    expect(estimated.fill.charges, estimated.estimatedCharges);
    final overridden = PaperOrder.estimate(
      raw,
      ChargeTable.defaults(),
      chargesOverride: Charges(123),
    );
    expect(overridden.fill.charges.total, 123);
    expect(overridden.estimatedCharges, estimated.estimatedCharges);
    expect(raw.charges.total, 0);
    expect(balance([overridden]).cashPaise, 50000000 - 123);
  });

  test('dated STT: an override still wins over the 1 Apr 2026 rate', () {
    final sell = fill('sell', future, Side.sell, '75', '25100', 10);
    final estimated = PaperOrder.estimate(sell, ChargeTable.defaults());
    expect(
      LocalDate.fromEpochMs(sell.at).isBefore(LocalDate(2026, 4, 1)),
      isFalse,
    );
    expect(estimated.estimatedCharges!.parts[ChargePart.stt], 94125);
    final overridden = PaperOrder.estimate(
      sell,
      ChargeTable.defaults(),
      chargesOverride: Charges(4000),
    );
    expect(overridden.fill.charges.total, 4000);
    expect(overridden.estimatedCharges, estimated.estimatedCharges);
  });

  test('partial close releases exact proportional collateral and flip reserves only new quantity', () {
    final buy = PaperOrder(
      fill('buy', future, Side.buy, '3', '100', 10),
      openingMarginPaise: 10001,
    );
    final one = PaperOrder(fill('one', future, Side.sell, '1', '110', 11));
    final partial = balance([buy, one], cash: 100000);
    expect(partial.cashPaise, 101000);
    expect(partial.marginPaise, 6667);
    final flip = balance([
      buy,
      one,
      PaperOrder(
        fill('flip', future, Side.sell, '3', '110', 12),
        openingMarginPaise: 2000,
      ),
    ], cash: 100000);
    expect(flip.cashPaise, 103000);
    expect(flip.marginPaise, 2000);
    expect(flip.matched.open.single.direction, Direction.short);
    expect(flip.matched.open.single.openQuantity, d('1'));
  });

  test('multiple opening lots keep their own collateral and default uses opening notional', () {
    final state = balance([
      PaperOrder(
        fill('a', future, Side.buy, '3', '100', 10),
        openingMarginPaise: 10001,
      ),
      PaperOrder(fill('b', future, Side.buy, '2', '200', 11)),
      PaperOrder(fill('c', future, Side.sell, '4', '150', 12)),
    ], cash: 100000);
    expect(state.marginPaise, 4000); // half of 20% × ₹400
    expect(state.cashPaise, 110000); // 3×₹50 - 1×₹50
  });

  test('long options pay premium, shorts lock margin and unearned premium', () {
    final buy = PaperOrder(fill('buy', option, Side.buy, '75', '80', 10));
    final long = balance([buy]);
    expect(long.cashPaise, 49400000);
    expect(long.marginPaise, 0);
    expect(long.valueAt({option.key: d('100')}), 50150000);
    final short = balance([
      PaperOrder(
        fill('sell', option, Side.sell, '75', '80', 10),
        openingMarginPaise: 10000000,
      ),
    ]);
    expect(short.cashPaise, 50600000);
    expect(short.shortSaleProceedsPaise, 600000);
    expect(short.availablePaise, 40000000);
    expect(short.valueAt({option.key: d('100')}), 49850000);
    expect(
      evaluate([
        PaperOrder(
          fill('sell', option, Side.sell, '75', '80', 10),
          openingMarginPaise: 100,
        ),
      ], cash: 0),
      isA<PaperRefused>(),
    );
  });

  test('worthless option expiry closes premium liability or asset and releases collateral', () {
    final sell = PaperOrder(
      fill('sell', option, Side.sell, '75', '80', 10),
      openingMarginPaise: 10000000,
    );
    final open = balance([sell]).matched.open.single;
    final expiry = PositionMatcher.expiryFill(
      open,
      d('0'),
      id: 'expiry',
      at: DateTime(2026, 11, 25, 15).millisecondsSinceEpoch,
    );
    final closed = balance([sell, PaperOrder(expiry)]);
    expect(closed.cashPaise, 50600000);
    expect(closed.marginPaise, 0);
    expect(closed.shortSaleProceedsPaise, 0);
  });

  test('equity shorts cannot fund themselves with sale proceeds', () {
    final sell = PaperOrder(
      fill('sell', tcs, Side.sell, '10', '100', 10, product: Product.intraday),
    );
    final state = balance([sell], cash: 100000);
    expect(state.cashPaise, 200000);
    expect(state.marginPaise, 20000);
    expect(state.availablePaise, 80000);
    expect(evaluate([sell], cash: 10000), isA<PaperRefused>());
  });

  test(
    'cash and margin are checked at each historical step, including charges',
    () {
      final buy = PaperOrder(
        fill('buy', tcs, Side.buy, '1', '100', 10, charges: 1),
      );
      final futureSell = PaperOrder(
        fill('short', future, Side.sell, '1', '100', 10),
        openingMarginPaise: 10001,
      );
      expect(
        evaluate([buy], cash: 10000, kind: PaperPortfolioKind.investing),
        isA<PaperRefused>(),
      );
      expect(evaluate([futureSell], cash: 10000), isA<PaperRefused>());
      expect(
        evaluate([
          PaperOrder(fill('buy', option, Side.buy, '75', '80', 10)),
        ], cash: 500000),
        isA<PaperRefused>(),
      );
      // A profitable later fill must not make an unaffordable earlier order valid.
      expect(
        evaluate(
          [buy, PaperOrder(fill('sell', tcs, Side.sell, '1', '200', 11))],
          cash: 10000,
          kind: PaperPortfolioKind.investing,
        ),
        isA<PaperRefused>(),
      );
    },
  );

  test('portfolio kinds, negative cash, margin and duplicate fills refuse explicitly', () {
    expect(evaluate([], cash: -1), isA<PaperRefused>());
    expect(evaluate([], margin: '0'), isA<PaperRefused>());
    expect(evaluate([], margin: '101'), isA<PaperRefused>());
    expect(
      evaluate([
        PaperOrder(fill('f', future, Side.buy, '1', '100', 10)),
      ], kind: PaperPortfolioKind.investing),
      isA<PaperRefused>(),
    );
    expect(
      evaluate([PaperOrder(fill('d', tcs, Side.buy, '1', '100', 10))]),
      isA<PaperRefused>(),
    );
    expect(
      evaluate([
        PaperOrder(fill('s', tcs, Side.sell, '1', '100', 10)),
      ], kind: PaperPortfolioKind.investing),
      isA<PaperRefused>(),
    );
    expect(
      evaluate([
        PaperOrder(
          fill('f', future, Side.buy, '1', '100', 10),
          openingMarginPaise: -1,
        ),
      ]),
      isA<PaperRefused>(),
    );
    expect(
      evaluate([
        PaperOrder(
          fill('o', option, Side.buy, '1', '100', 10),
          openingMarginPaise: 1,
        ),
      ]),
      isA<PaperRefused>(),
    );
    final a = PaperOrder(fill('a', future, Side.buy, '1', '100', 10));
    expect(evaluate([a, a]), isA<PaperRefused>());
    expect(
      evaluate([a, PaperOrder(fill('b', option, Side.buy, '1', '100', 10))]),
      isA<PaperRefused>(),
    );
    expect(
      evaluate([a, PaperOrder(fill('a', future, Side.buy, '1', '100', 11))]),
      isA<PaperRefused>(),
    );
  });

  test('replay follows time and sequence regardless of input list order', () {
    final buy = PaperOrder(fill('buy', tcs, Side.buy, '1', '100', 10));
    final sell = PaperOrder(
      fill('sell', tcs, Side.sell, '1', '120', 10, seq: 1),
    );
    expect(
      balance(
        [sell, buy],
        cash: 10000,
        kind: PaperPortfolioKind.investing,
      ).cashPaise,
      12000,
    );
  });

  test(
    'invalid shape and overflow return refusals rather than empty state',
    () {
      expect(
        evaluate([PaperOrder(fill('zero', future, Side.buy, '0', '100', 10))]),
        isA<PaperRefused>(),
      );
      final sell = PaperOrder(fill('sell', option, Side.sell, '1', '1', 10));
      expect(evaluate([sell], cash: 9223372036854775807), isA<PaperRefused>());
      expect(balance([]).cashPaise, 50000000);
    },
  );

  test('paper sources cannot import ledger writers, investment owners or the ledger runtime', () {
    // PLAN §5.3: the whole folder stays away from entries; only the module and repository may open the
    // database (their own `paper_records` table), and the engine and model stay pure.
    final ledger = RegExp(
      r'''(?:import|export)\s+['"][^'"]*(?:orbit_dao|ledger_store|/investments/|entry_write|budget)''',
    );
    final database = RegExp(r'''(?:import|export)\s+['"][^'"]*(?:orbit_database|core/database/|orbit_runtime)''');
    const dbAllowed = {'paper_module.dart', 'paper_repository.dart'};
    final files = Directory('lib/features/paper')
        .listSync(recursive: true)
        .whereType<File>()
        .where((f) => f.path.endsWith('.dart'));
    for (final file in files) {
      final text = file.readAsStringSync();
      expect(ledger.hasMatch(text), isFalse, reason: file.path);
      if (!dbAllowed.contains(file.uri.pathSegments.last)) {
        expect(database.hasMatch(text), isFalse, reason: file.path);
      }
    }
  });
}
