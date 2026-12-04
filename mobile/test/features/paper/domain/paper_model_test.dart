// F2 phase B: paper record codec and backup module. All data synthetic; virtual money in paise.
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/core/utils/dates.dart';
import 'package:orbit/core/utils/exact_decimal.dart';
import 'package:orbit/features/backup/data/portable_modules.dart';
import 'package:orbit/features/paper/data/paper_module.dart';
import 'package:orbit/features/paper/domain/paper_engine.dart';
import 'package:orbit/features/paper/domain/paper_model.dart';
import 'package:orbit/features/trading/domain/engine/charge_table.dart';
import 'package:orbit/features/trading/domain/engine/contract.dart';
import 'package:orbit/features/trading/domain/engine/fill.dart';
import 'package:orbit/shared/ledger/domain/models.dart' show OrbitData;

ExactDecimal d(String s) => ExactDecimal.parse(s);
const _noLedger = OrbitData(groups: [], accounts: [], categories: [], txs: [], recurring: [], currencies: []);
int at(int day, [int hour = 10]) => DateTime(2026, 11, day, hour).millisecondsSinceEpoch;

final portfolio = PaperPortfolio(
  id: 'p1',
  name: 'F&O practice',
  kind: PaperPortfolioKind.trading,
  startingCashPaise: 50000000,
  defaultMarginPercent: d('20'),
  createdAt: at(1),
);

final fut = Contract.future('NIFTY', LocalDate(2026, 11, 25), lotSize: 75);
final ce = Contract.option('NIFTY', LocalDate(2026, 11, 25), d('25000'), OptionType.ce, lotSize: 75);

PaperOrderRecord order(
  String id,
  Contract c,
  Side side,
  String qty,
  String price,
  int time, {
  int? margin,
  Charges? charges,
  Charges? estimated,
}) {
  return PaperOrderRecord(
    portfolioId: 'p1',
    fill: Fill(
      id: id,
      contract: c,
      product: Product.carry,
      side: side,
      at: time,
      quantity: d(qty),
      price: d(price),
      charges: charges ?? Charges(0),
    ),
    estimatedCharges: estimated,
    marginPaise: margin,
  );
}

void main() {
  final records = <PaperRecord>[
    portfolio,
    PaperCash(id: 'c1', portfolioId: 'p1', at: at(2), amountPaise: 1000000),
    order(
      'o1',
      fut,
      Side.sell,
      '75',
      '25100',
      at(3),
      margin: 15000000,
      charges: Charges.ofParts({ChargePart.brokerage: 2000, ChargePart.stt: 37650}),
      estimated: Charges.ofParts({ChargePart.brokerage: 2000, ChargePart.stt: 37650, ChargePart.gst: 980}),
    ),
    order('o2', ce, Side.buy, '75', '120', at(3, 11)),
    PaperMark(portfolioId: 'p1', contractKey: ce.key, price: d('0'), at: at(4)),
    PaperJournal(
      positionId: 'o1',
      portfolioId: 'p1',
      plan: 'Fade the gap',
      tags: {'news', 'breakout'},
      updatedAt: at(4),
    ),
  ];

  test('every record kind survives a JSON round trip exactly', () {
    final s = PaperCodec.build(records);
    final rows = {for (final r in s.records) r.key: PaperCodec.encode(r)};
    expect(
      rows.keys,
      containsAll(['portfolio:p1', 'cash:c1', 'order:o1', 'order:o2', 'mark:p1:${ce.key}', 'journal:o1']),
    );
    final again = PaperCodec.decodeRows(rows);
    expect({for (final r in again.records) r.key: PaperCodec.encode(r)}, rows);
    final o1 = again.orders['o1']!;
    expect(o1.chargesOverridden, isTrue);
    expect(o1.marginPaise, 15000000);
    expect(o1.fill.contract, fut);
    expect(again.journals['o1']!.tags, {'breakout', 'news'});
    expect((jsonDecode(rows['journal:o1']!) as Map<String, Object?>)['tags'], ['breakout', 'news']);
  });

  test('a snapshot replays its portfolio', () {
    final s = PaperCodec.build(records);
    final r = s.evaluate('p1') as PaperBalance;
    expect(r.matched.open, hasLength(2));
    expect(r.marginPaise, 15000000);
    // 5,00,000 + 10,000 top-up − 9,000 premium − 396.50 charges.
    expect(r.cashPaise, 50000000 + 1000000 - 900000 - 39650);
    expect(s.evaluate('missing'), isA<PaperRefused>());
  });

  group('strict decoding', () {
    String row(PaperRecord r) => PaperCodec.encode(r);
    Map<String, Object?> json(PaperRecord r) => jsonDecode(row(r)) as Map<String, Object?>;

    void refused(Map<String, Object?> raw) => expect(() => PaperCodec.fromJson(raw), throwsFormatException);

    test('unknown, missing and mistyped fields', () {
      refused({...json(portfolio), 'extra': 1});
      refused(json(portfolio)..remove('archived'));
      refused({...json(portfolio), 'startingCashPaise': '5'});
      refused({...json(portfolio), 'type': 'crypto'});
      refused({...json(portfolio), 'name': ' padded '});
      refused({...json(portfolio), 'defaultMarginPercent': '101'});
      refused({...json(portfolio), 'defaultMarginPercent': '20.0'});
      refused({...json(portfolio), 'id': 'has space'});
      refused({'kind': 'nope'});
      refused({...json(records[1]), 'amountPaise': 0});
    });

    test('orders: non-canonical decimals, broken contracts, bad charges', () {
      final o = json(records[3]);
      refused({...o, 'quantity': '75.0'});
      refused({...o, 'price': '1e2'});
      refused({
        ...o,
        'contract': {...(o['contract'] as Map), 'strike': '25000.00'},
      });
      refused({
        ...o,
        'contract': {...(o['contract'] as Map), 'lotSize': 0},
      });
      refused({
        ...o,
        'contract': {...(o['contract'] as Map), 'symbol': 'nifty'},
      });
      refused({
        ...o,
        'contract': {'segment': 'equity', 'exchange': 'nse', 'symbol': 'TCS', 'lotSize': 1},
      });
      refused({
        ...o,
        'charges': {
          'total': 5,
          'parts': {'brokerage': 4},
        },
      });
      refused({
        ...o,
        'charges': {'total': 5, 'parts': <Object?, Object?>{}},
      });
      refused({...o, 'marginPaise': 0});
      refused({...o, 'quantity': '0'});
    });

    test('row key must match the record', () {
      expect(() => PaperCodec.decode('portfolio:other', row(portfolio)), throwsFormatException);
      expect(() => PaperCodec.decode('portfolio:p1', 'not json'), throwsFormatException);
    });

    test('references and replay are checked as a whole', () {
      expect(() => PaperCodec.build([records[1]]), throwsFormatException);
      expect(() => PaperCodec.build([portfolio, portfolio]), throwsFormatException);
      // A withdrawal bigger than the cash makes the portfolio impossible to replay.
      expect(
        () => PaperCodec.build([portfolio, PaperCash(id: 'w', portfolioId: 'p1', at: at(2), amountPaise: -60000000)]),
        throwsA(
          isA<PaperReplayRefused>().having(
            (e) => e.refusal.message,
            'message',
            contains('Not enough available virtual cash'),
          ),
        ),
      );
      expect(
        () => PaperCodec.build([
          portfolio,
          PaperCash(id: 'x', portfolioId: 'p1', at: at(2), amountPaise: 1),
          order('x', fut, Side.buy, '75', '1', at(3)),
        ]),
        throwsFormatException,
      );
    });
  });

  group('backup module', () {
    test('fromBackup accepts good rows and blocks damaged ones', () {
      final good = [for (final r in records) jsonDecode(PaperCodec.encode(r)) as Map<String, dynamic>];
      final ok = PaperModule.fromBackup(good);
      expect(ok.findings, isEmpty);
      expect(ok.rows, hasLength(records.length));
      expect(PaperModule.staticFindings(ok, _noLedger), isEmpty);

      final damaged = PaperModule.fromBackup([
        ...good,
        {'kind': 'portfolio'},
      ]);
      expect(damaged.findings.single.code, 'paper_integrity');
      expect(PaperModule.staticFindings(damaged, _noLedger), damaged.findings);
    });

    test('an old backup without practice data restores empty', () {
      final none = PaperModule.fromBackup(const []);
      expect(none.findings, isEmpty);
      expect(none.rows, isEmpty);
    });

    test('registered once, as "paper"', () {
      expect(PortableModules.names, contains('paper'));
      expect(PortableModules.restoreOrder.where((n) => n == 'paper'), hasLength(1));
    });
  });

  test('default charge table is the dated estimate', () {
    expect(PaperCodec.chargeTable().schedules.first.from, ChargeTable.defaults().schedules.first.from);
  });
}
