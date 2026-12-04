// F2 phase A: shared trading engine. All data synthetic; money in paise.
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/core/utils/checked_math.dart';
import 'package:orbit/core/utils/dates.dart';
import 'package:orbit/core/utils/exact_decimal.dart';
import 'package:orbit/features/trading/domain/engine/contract.dart';
import 'package:orbit/features/trading/domain/engine/fill.dart';
import 'package:orbit/features/trading/domain/engine/position_matcher.dart';

ExactDecimal d(String s) => ExactDecimal.parse(s);
int at(int day, [int hour = 10, int minute = 0]) => DateTime(2026, 11, day, hour, minute).millisecondsSinceEpoch;

final reliance = Contract.equity('reliance');
final niftyCe = Contract.option(
  'NIFTY',
  LocalDate(2026, 11, 25),
  d('25000'),
  OptionType.ce,
  lotSize: 75,
);
final niftyFut = Contract.future('NIFTY', LocalDate(2026, 11, 25), lotSize: 75);

Fill fill(
  String id,
  Contract c,
  Side side,
  String qty,
  String price,
  int time, {
  Product product = Product.intraday,
  int charges = 0,
  int seq = 0,
}) => Fill(
  id: id,
  contract: c,
  product: product,
  side: side,
  at: time,
  seq: seq,
  quantity: d(qty),
  price: d(price),
  charges: Charges(charges),
);

MatchOk ok(List<Fill> fills) {
  final r = PositionMatcher.match(fills);
  if (r is MatchInvalid) fail('expected match, got $r');
  return r as MatchOk;
}

String invalid(List<Fill> fills) {
  final r = PositionMatcher.match(fills);
  expect(r, isA<MatchInvalid>());
  return (r as MatchInvalid).reason;
}

void main() {
  group('contract', () {
    test('keys and labels', () {
      expect(reliance.key, 'EQ:NSE:RELIANCE');
      expect(niftyFut.key, 'FUT:NSE:NIFTY:2026-11-25');
      expect(niftyCe.key, 'OPT:NSE:NIFTY:2026-11-25:25000:CE');
      expect(
        Contract.option(
          'NIFTY',
          LocalDate(2026, 11, 25),
          d('25000.50'),
          OptionType.pe,
          lotSize: 75,
        ).key,
        'OPT:NSE:NIFTY:2026-11-25:25000.5:PE',
      );
      expect(niftyCe.label, 'NIFTY 25 Nov 25000 CE');
      expect(Contract.equity('TCS', exchange: Exchange.bse).key, 'EQ:BSE:TCS');
    });

    test('bad contracts are refused', () {
      expect(() => Contract.equity(' '), throwsArgumentError);
      expect(
        () => Contract.future('NIFTY', LocalDate(2026, 11, 25), lotSize: 0),
        throwsArgumentError,
      );
      expect(
        () => Contract.option(
          'NIFTY',
          LocalDate(2026, 11, 25),
          d('0'),
          OptionType.ce,
          lotSize: 75,
        ),
        throwsArgumentError,
      );
    });

    test('charges must add up', () {
      expect(() => Charges(10, {ChargePart.brokerage: 5}), throwsArgumentError);
      expect(() => Charges(-1), throwsArgumentError);
      expect(
        Charges.ofParts({ChargePart.brokerage: 2000, ChargePart.stt: 500}).total,
        2500,
      );
    });
  });

  test('charge parts cannot wrap into a plausible total', () {
    const max = 9223372036854775807;
    final parts = {
      ChargePart.brokerage: max,
      ChargePart.stt: max,
      ChargePart.other: 3,
    };
    expect(() => Charges(1, parts), throwsA(isA<OverflowError>()));
    expect(() => Charges.ofParts(parts), throwsA(isA<OverflowError>()));
  });

  group('Example A: intraday round trip', () {
    test('profit, charges and net', () {
      final m = ok([
        fill(
          'b',
          reliance,
          Side.buy,
          '100',
          '2500',
          at(10, 9, 30),
          charges: 2000,
        ),
        fill(
          's',
          reliance,
          Side.sell,
          '100',
          '2520',
          at(10, 15),
          charges: 2500,
        ),
      ]);
      final p = m.positions.single;
      expect(p.isOpen, isFalse);
      expect(p.id, 'b');
      expect(p.direction, Direction.long);
      expect(p.realisedGrossPaise, 200000);
      expect(p.chargesPaise, 4500);
      expect(p.realisedNetPaise, 195500);
      final c = p.closes.single;
      expect(c.buyValuePaise, 25000000);
      expect(c.sellValuePaise, 25200000);
      expect(c.closeChargesPaise, 2500);
      expect(c.openChargesPaise, 2000);
      expect(c.closeKind, isNull);
      expect(p.needsReview(LocalDate(2026, 11, 11)), isFalse);
    });
  });

  group('Example B: options', () {
    test('sold two days later', () {
      final m = ok([
        fill(
          'b',
          niftyCe,
          Side.buy,
          '75',
          '120',
          at(10),
          product: Product.carry,
          charges: 3000,
        ),
        fill(
          's',
          niftyCe,
          Side.sell,
          '75',
          '150',
          at(12),
          product: Product.carry,
          charges: 3000,
        ),
      ]);
      final p = m.positions.single;
      expect(p.realisedGrossPaise, 225000);
      expect(p.realisedNetPaise, 219000);
      expect(p.closes.single.closeKind, CloseKind.sale);
    });

    test('expires worthless through the expiry fill', () {
      final open = ok([
        fill(
          'b',
          niftyCe,
          Side.buy,
          '75',
          '80',
          at(10),
          product: Product.carry,
        ),
      ]);
      final p = open.positions.single;
      expect(p.isOpen, isTrue);
      expect(p.unrealisedGrossPaise(d('0')), -600000);
      final exp = PositionMatcher.expiryFill(
        p,
        d('0'),
        id: 'x',
        at: at(25, 15, 30),
      );
      expect(exp.side, Side.sell);
      expect(exp.quantity, d('75'));
      final m = ok([
        fill(
          'b',
          niftyCe,
          Side.buy,
          '75',
          '80',
          at(10),
          product: Product.carry,
        ),
        exp,
      ]);
      final c = m.positions.single.closes.single;
      expect(c.grossPaise, -600000);
      expect(c.closeKind, CloseKind.expiry);
      expect(c.origin, FillOrigin.expiry);
      expect(m.positions.single.isOpen, isFalse);
    });

    test('in the money at expiry counts as exercised', () {
      final b = fill(
        'b',
        niftyCe,
        Side.buy,
        '75',
        '80',
        at(10),
        product: Product.carry,
      );
      final p = ok([b]).positions.single;
      final m = ok([
        b,
        PositionMatcher.expiryFill(p, d('100'), id: 'x', at: at(25, 15, 30)),
      ]);
      expect(m.positions.single.closes.single.closeKind, CloseKind.exercise);
      expect(m.positions.single.realisedGrossPaise, 150000);
    });

    test('expiry fill rules', () {
      final b = fill(
        'b',
        niftyCe,
        Side.buy,
        '75',
        '80',
        at(10),
        product: Product.carry,
      );
      final p = ok([b]).positions.single;
      final exp = PositionMatcher.expiryFill(
        p,
        d('0'),
        id: 'x',
        at: at(25, 15, 30),
      );
      expect(invalid([exp]), contains('only close'));
      expect(
        invalid([b, exp.copyWith(quantity: d('150'))]),
        contains('cannot close more'),
      );
      expect(
        () => PositionMatcher.expiryFill(
          ok([fill('e', reliance, Side.buy, '1', '1', at(10))]).positions.single,
          d('0'),
          id: 'x',
          at: at(11),
        ),
        throwsArgumentError,
      );
    });
  });

  group('Example C: short futures', () {
    test('sell first, buy back', () {
      final m = ok([
        fill(
          's',
          niftyFut,
          Side.sell,
          '75',
          '25100',
          at(10),
          product: Product.carry,
        ),
        fill(
          'b',
          niftyFut,
          Side.buy,
          '75',
          '25000',
          at(11),
          product: Product.carry,
        ),
      ]);
      final p = m.positions.single;
      expect(p.direction, Direction.short);
      expect(p.realisedGrossPaise, 750000);
      final c = p.closes.single;
      expect(c.sellValuePaise, 188250000);
      expect(c.buyValuePaise, 187500000);
    });

    test('unrealised on a short', () {
      final p = ok([
        fill(
          's',
          niftyFut,
          Side.sell,
          '75',
          '25100',
          at(10),
          product: Product.carry,
        ),
      ]).positions.single;
      expect(p.unrealisedGrossPaise(d('25000')), 750000);
      expect(p.unrealisedGrossPaise(d('25200')), -750000);
    });
  });

  group('matching', () {
    test('partial closes over several lots, FIFO, charges shared exactly', () {
      final m = ok([
        fill('b1', reliance, Side.buy, '3', '100', at(10, 10), charges: 100),
        fill('b2', reliance, Side.buy, '3', '110', at(10, 11), charges: 100),
        fill('s1', reliance, Side.sell, '4', '120', at(10, 12), charges: 100),
      ]);
      final p = m.positions.single;
      expect(p.isOpen, isTrue);
      expect(p.openQuantity, d('2'));
      final c = p.closes.single;
      expect(c.matched.map((x) => x.openFillId), ['b1', 'b2']);
      expect(c.matched.map((x) => x.quantity), [d('3'), d('1')]);
      expect(c.buyValuePaise, 30000 + 11000);
      expect(c.openChargesPaise, 100 + 33);
      expect(p.openLots.single.chargesPaise, 67);
      expect(p.openLots.single.valuePaise, 22000);
      expect(p.chargesPaise, 300);
      expect(p.averageOpenPrice(), d('110.0000'));
      expect(p.unrealisedGrossPaise(d('115')), 1000);
    });

    test('a fill bigger than the position flips it', () {
      final m = ok([
        fill('b', reliance, Side.buy, '2', '100', at(10, 10), charges: 0),
        fill('s', reliance, Side.sell, '5', '110', at(10, 11), charges: 50),
        fill('c', reliance, Side.buy, '3', '105', at(10, 12)),
      ]);
      expect(m.positions, hasLength(2));
      final first = m.positions[0], second = m.positions[1];
      expect(first.id, 'b');
      expect(first.isOpen, isFalse);
      expect(first.closes.single.closeChargesPaise, 20);
      expect(first.realisedGrossPaise, 2000);
      expect(second.id, 's');
      expect(second.direction, Direction.short);
      expect(second.closes.single.openChargesPaise, 30);
      expect(second.closes.single.sellValuePaise, 33000);
      expect(second.realisedGrossPaise, 1500);
      expect(second.isOpen, isFalse);
      expect(m.positionOfFill('s'), same(first));
      expect(first.chargesPaise + second.chargesPaise, 50);
    });

    test('products and contracts are separate books', () {
      final m = ok([
        fill('a', reliance, Side.buy, '1', '100', at(10, 10)),
        fill(
          'b',
          reliance,
          Side.sell,
          '1',
          '100',
          at(10, 10),
          product: Product.carry,
        ),
        fill('c', Contract.equity('TCS'), Side.buy, '1', '100', at(10, 10)),
      ]);
      expect(m.positions, hasLength(3));
      expect(
        m.positions.where((p) => p.direction == Direction.short).single.product,
        Product.carry,
      );
    });

    test('order is by time then seq, not list order', () {
      final m = ok([
        fill('s', reliance, Side.sell, '1', '110', at(10, 11)),
        fill('b', reliance, Side.buy, '1', '100', at(10, 10)),
      ]);
      expect(m.positions.single.direction, Direction.long);
      final same = ok([
        fill('s', reliance, Side.sell, '1', '110', at(10, 10), seq: 2),
        fill('b', reliance, Side.buy, '1', '100', at(10, 10), seq: 1),
      ]);
      expect(same.positions.single.realisedGrossPaise, 1000);
    });

    test('closes list is ordered by time', () {
      final m = ok([
        fill('a', reliance, Side.buy, '1', '100', at(10, 10)),
        fill('b', Contract.equity('TCS'), Side.buy, '1', '100', at(10, 10)),
        fill('c', Contract.equity('TCS'), Side.sell, '1', '100', at(10, 11)),
        fill('d', reliance, Side.sell, '1', '100', at(10, 12)),
      ]);
      expect(m.closes.map((c) => c.closeFillId), ['c', 'd']);
      expect(m.open, isEmpty);
      expect(m.closed, hasLength(2));
    });

    test('intraday left open needs review; carry does not', () {
      final m = ok([
        fill('a', reliance, Side.buy, '1', '100', at(10, 10)),
        fill(
          'f',
          niftyFut,
          Side.buy,
          '75',
          '25000',
          at(10, 10),
          product: Product.carry,
        ),
      ]);
      final intraday = m.positions.firstWhere(
        (p) => p.product == Product.intraday,
      );
      final carry = m.positions.firstWhere((p) => p.product == Product.carry);
      expect(intraday.needsReview(LocalDate(2026, 11, 10)), isFalse);
      expect(intraday.needsReview(LocalDate(2026, 11, 11)), isTrue);
      expect(carry.needsReview(LocalDate(2026, 11, 11)), isFalse);
    });

    test('no fills, no positions', () {
      expect(ok([]).positions, isEmpty);
    });
  });

  group('refusals', () {
    test('shape problems', () {
      expect(
        invalid([fill('a', reliance, Side.buy, '0', '100', at(10))]),
        contains('more than zero'),
      );
      expect(
        invalid([fill('a', reliance, Side.buy, '1.5', '100', at(10))]),
        contains('whole number'),
      );
      expect(
        invalid([fill('a', reliance, Side.buy, '1', '0', at(10))]),
        contains('Price'),
      );
      expect(
        invalid([fill('', reliance, Side.buy, '1', '1', at(10))]),
        contains('no id'),
      );
      expect(
        invalid([
          Fill(
            id: 'a',
            contract: reliance,
            product: Product.intraday,
            side: Side.buy,
            at: at(10),
            quantity: d('1'),
            price: d('1'),
            closeKind: CloseKind.sale,
          ),
        ]),
        contains('Only options'),
      );
    });

    test('duplicate ids and duplicate times', () {
      expect(
        invalid([
          fill('a', reliance, Side.buy, '1', '1', at(10)),
          fill('a', reliance, Side.buy, '1', '1', at(11)),
        ]),
        contains('share the id'),
      );
      expect(
        invalid([
          fill('a', reliance, Side.buy, '1', '1', at(10)),
          fill('b', reliance, Side.buy, '1', '1', at(10)),
        ]),
        contains('same time'),
      );
    });

    test('no trades after expiry', () {
      expect(
        invalid([
          fill(
            'a',
            niftyFut,
            Side.buy,
            '75',
            '1',
            at(26),
            product: Product.carry,
          ),
        ]),
        contains('expired on 2026-11-25'),
      );
      ok([
        fill(
          'a',
          niftyFut,
          Side.buy,
          '75',
          '1',
          at(25, 15),
          product: Product.carry,
        ),
      ]);
    });

    test('huge value is refused, not overflowed', () {
      expect(
        invalid([
          fill('a', reliance, Side.buy, '99999999999', '99999999999', at(10)),
        ]),
        contains('too large'),
      );
    });
  });
}
