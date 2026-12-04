import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/core/utils/dates.dart';
import 'package:orbit/core/utils/exact_decimal.dart';
import 'package:orbit/features/investments/domain/investment_ledger.dart';
import 'package:orbit/features/investments/domain/investment_model.dart';
import 'package:orbit/features/investments/domain/posting.dart';
import 'package:orbit/features/investments/domain/report/ipo_realised_report.dart';
import 'package:orbit/shared/ledger/domain/models.dart';

import '../../fixture.dart';

int day(String s) => LocalDate.parse(s).startOfDayEpochMs;
Tx tx(
  String id,
  String type,
  int at,
  int amount, {
  String from = 'ipo',
  String? to,
}) => Tx(
  id: id,
  type: type,
  date: at,
  accountId: from,
  toAccountId: to,
  amount: amount,
  categoryId: null,
  note: '',
  description: '',
  createdAt: 0,
  updatedAt: 0,
);

class IpoFixture {
  final f = Fixture();
  final events = <IpoEvent>[];
  final entries = <Tx>[];
  void apply(int at, int amount, {String id = 'apply', int seq = 0}) {
    events.add(
      IpoEvent(
        id: id,
        kind: IpoEventKind.apply,
        at: at,
        seq: seq,
        amountPaise: amount,
        txId: id,
      ),
    );
    entries.add(tx(id, TxType.transfer, at, amount, from: 'wallet', to: 'ipo'));
  }

  void allot(String id, int at, String q, int cost, {int seq = 0}) => events.add(
    IpoEvent(
      id: id,
      kind: IpoEventKind.allot,
      at: at,
      seq: seq,
      amountPaise: cost,
      quantity: q,
    ),
  );
  void sale(
    String id,
    int at,
    String q,
    int cost,
    int profit, {
    int seq = 0,
    bool linkZero = false,
  }) {
    final pnl = profit != 0 || linkZero ? '$id-pnl' : null;
    events.add(
      IpoEvent(
        id: id,
        kind: IpoEventKind.sell,
        at: at,
        seq: seq,
        amountPaise: cost,
        quantity: q,
        txId: id,
        pnlTxId: pnl,
      ),
    );
    entries.add(tx(id, TxType.transfer, at, cost + profit, to: 'wallet'));
    if (pnl != null) {
      entries.add(
        tx(
          pnl,
          profit < 0 ? TxType.expense : TxType.income,
          at + 1,
          profit.abs(),
        ),
      );
    }
  }

  void adjust(String id, int at, int amount) {
    events.add(
      IpoEvent(
        id: id,
        kind: IpoEventKind.adjust,
        at: at,
        seq: 0,
        amountPaise: amount,
        txId: id,
      ),
    );
    entries.add(tx(id, TxType.expense, at, amount));
  }

  Book book({bool closed = false}) => (
    f.empty.copyWith(
      ipos: [
        IpoApplication(
          id: 'app',
          instrumentId: 'x',
          fundingAccountId: 'wallet',
          closed: closed,
          events: List.of(events),
        ),
      ],
    ),
    f.data.copyWith(txs: List.of(entries)),
  );
}

IpoFixture sample() => IpoFixture()
  ..apply(day('2026-01-01'), 5000)
  ..allot('first', day('2026-01-02'), '10', 1000)
  ..allot('second', day('2026-01-03'), '20', 4000)
  ..sale('sale', day('2026-01-04'), '12', 2400, 600);
IpoRealisedReport read(Book b, [String id = 'x']) => IpoRealisedReport.of(b.$1, b.$2, id);
IpoRealisedReady ready(Book b) => read(b) as IpoRealisedReady;
void main() {
  test(
    'R1 mismatch keeps saved money separate from oldest-first date attribution',
    () {
      final b = sample().book();
      expect(InvestmentLedger.validate(b.$1, b.$2), isEmpty);
      final s = ready(b).sales.single;
      expect(s.applicationId, 'app');
      expect(s.instrumentId, 'x');
      expect(s.saleEventId, 'sale');
      expect(s.soldOn, LocalDate(2026, 1, 4));
      expect(s.quantity, ExactDecimal.fromInt(12));
      expect(s.recordedCostPaise, 2400);
      expect(s.saleValuePaise, 3000);
      expect(s.recordedGrossPaise, 600);
      expect(s.txId, 'sale');
      expect(s.pnlTxId, 'sale-pnl');
      expect(s.entryIds, {'sale', 'sale-pnl'});
      expect(s.dateAllocations.map((a) => a.allotmentEventId), [
        'first',
        'second',
      ]);
      expect(s.dateAllocations.map((a) => a.quantity.toPlainString()), [
        '10',
        '2',
      ]);
      expect(s.dateAllocations.map((a) => a.daysHeld), [2, 1]);
    },
  );
  test('partial then final sale conserves quantities and paise, including closed app', () {
    final f = sample()..sale('final', day('2026-02-01'), '18', 2600, -300);
    final r = ready(f.book(closed: true));
    expect(r.sales.map((s) => s.recordedCostPaise), [2400, 2600]);
    expect(r.sales.map((s) => s.recordedGrossPaise), [600, -300]);
    expect(r.sales.last.dateAllocations.single.allotmentEventId, 'second');
    expect(
      r.sales.expand((s) => s.dateAllocations).fold(ExactDecimal.zero, (q, a) => q + a.quantity),
      ExactDecimal.fromInt(30),
    );
    expect(r.sales.fold(0, (sum, s) => sum + s.recordedCostPaise), 5000);
    for (final s in r.sales) {
      expect(s.saleValuePaise - s.recordedGrossPaise, s.recordedCostPaise);
    }
  });
  test('absent P/L proves zero only when exact proceeds equal saved cost', () {
    final f = IpoFixture()
      ..apply(1, 1000)
      ..allot('held', 2, '10', 1000)
      ..sale('sale', 3, '5', 500, 0);
    final s = ready(f.book()).sales.single;
    expect(s.recordedGrossPaise, 0);
    expect(s.pnlEntryAbsent, isTrue);
    expect(s.entryIds, {'sale'});
    final b = f.book();
    expect(
      read((
        b.$1,
        b.$2.copyWith(
          txs: b.$2.txs.map((t) => t.id == 'sale' ? t.copyWith(amount: 501) : t).toList(),
        ),
      )),
      isA<IpoRealisedUnavailable>(),
    );
    final linked = IpoFixture()
      ..apply(1, 1000)
      ..allot('held', 2, '10', 1000)
      ..sale('sale', 3, '5', 500, 0, linkZero: true);
    expect(ready(linked.book()).sales.single.pnlEntryAbsent, isFalse);
  });
  test('Difference is a separate identified adjustment outside sale P/L', () {
    final f = IpoFixture()
      ..apply(1, 1200)
      ..allot('held', 2, '10', 1000)
      ..sale('sale', 3, '10', 1000, 150)
      ..adjust('difference', 4, 200);
    final r = ready(f.book(closed: true));
    expect(r.sales.single.recordedGrossPaise, 150);
    expect(r.adjustments.single.applicationId, 'app');
    expect(r.adjustments.single.eventId, 'difference');
    expect(r.adjustments.single.amountPaise, 200);
    expect(r.adjustments.single.entryIds, {'difference'});
    expect(() => r.adjustments.single.entryIds.clear(), throwsUnsupportedError);
  });
  test(
    'transferred allotment excluded from IPO-account quantity and date pool',
    () {
      final f = IpoFixture()
        ..apply(1, 1500)
        ..allot('transferred', 2, '5', 500)
        ..allot('kept', 3, '10', 1000)
        ..sale('sale', 4, '10', 1000, 0);
      final b = f.book();
      final app = b.$1.ipos.single;
      const transfer = Trade(
        id: 'trade',
        instrumentId: 'x',
        side: TradeSide.buy,
        at: 2,
        seq: 0,
        quantity: '5',
        price: '1',
        grossPaise: 500,
        chargesPaise: 0,
        cashAccountId: 'ipo',
        origin: TradeOrigin.ipo,
        ipoId: 'app',
        legs: [LegLink(PostingRole.purchase, 'transfer')],
      );
      final next = (
        b.$1.copyWith(
          trades: [transfer],
          ipos: [
            app.copyWith(
              events: [
                for (final e in app.events) e.id == 'transferred' ? e.copyWith(tradeId: 'trade', quantity: null) : e,
              ],
            ),
          ],
        ),
        b.$2.copyWith(
          txs: [
            ...b.$2.txs,
            tx('transfer', TxType.transfer, 2, 500, to: 'stocks'),
          ],
        ),
      );
      final s = ready(next).sales.single;
      expect(s.dateAllocations.single.allotmentEventId, 'kept');
      expect(s.dateAllocations.single.quantity, ExactDecimal.fromInt(10));
    },
  );
  test(
    'same-day seq and equal-seq ties preserve canonical stable saved ordering',
    () {
      final f = IpoFixture()
        ..apply(1, 300)
        ..allot('a', 2, '1', 100)
        ..allot('b', 2, '1', 100, seq: 1)
        ..allot('c', 2, '1', 100, seq: 1)
        ..sale('sale', 2, '3', 300, 1, seq: 2);
      final b = f.book();
      final app = b.$1.ipos.single;
      final e = app.events;
      final r = ready((
        b.$1.copyWith(
          ipos: [
            app.copyWith(events: [e[0], e[4], e[2], e[3], e[1]]),
          ],
        ),
        b.$2,
      ));
      expect(r.sales.single.dateAllocations.map((a) => a.allotmentEventId), [
        'a',
        'b',
        'c',
      ]);
      expect(r.sales.single.dateAllocations.map((a) => a.daysHeld), [0, 0, 0]);
    },
  );
  test(
    'calendar days cross leap day and midnight rather than elapsed durations',
    () {
      final f = IpoFixture()
        ..apply(day('2024-02-28'), 1000)
        ..allot('held', day('2024-02-28') + 86399999, '10', 1000)
        ..sale('sale', day('2024-03-01'), '10', 1000, -1);
      expect(ready(f.book()).sales.single.dateAllocations.single.daysHeld, 2);
    },
  );
  test('applications have independent pools even with matching event IDs', () {
    final a = sample().book();
    final f = IpoFixture()
      ..apply(day('2026-01-01'), 3000)
      ..allot('held', day('2026-01-02'), '3', 3000)
      ..sale('sale', day('2026-01-05'), '1', 1000, 50);
    final b = f.book();
    final second = IpoApplication(
      id: 'other',
      instrumentId: 'x',
      fundingAccountId: 'wallet',
      events: [
        for (final e in b.$1.ipos.single.events)
          e.copyWith(
            txId: e.txId == null ? null : 'b-${e.txId}',
            pnlTxId: e.pnlTxId == null ? null : 'b-${e.pnlTxId}',
          ),
      ],
    );
    final both = (
      a.$1.copyWith(ipos: [...a.$1.ipos, second]),
      a.$2.copyWith(
        txs: [
          ...a.$2.txs,
          ...b.$2.txs.map((t) => t.copyWith(id: 'b-${t.id}')),
        ],
      ),
    );
    final s = ready(both).sales;
    expect(s.map((r) => r.applicationId), ['app', 'other']);
    expect(s.last.dateAllocations.single.allotmentEventId, 'held');
    final bad = second.copyWith(
      events: [
        for (final e in second.events) e.kind == IpoEventKind.sell ? e.copyWith(quantity: '4') : e,
      ],
    );
    expect(
      read((both.$1.copyWith(ipos: [a.$1.ipos.single, bad]), both.$2)),
      isA<IpoRealisedUnavailable>(),
    );
  });
  test('missing or corrupt proceeds, P/L and Difference links unavailable', () {
    final f = sample()..adjust('difference', day('2026-01-05'), 1);
    f.events[0] = f.events[0].copyWith(amountPaise: 5001);
    f.entries[0] = f.entries[0].copyWith(amount: 5001);
    final b = f.book();
    for (final id in ['sale', 'sale-pnl', 'difference']) {
      expect(
        read((
          b.$1,
          b.$2.copyWith(txs: b.$2.txs.where((t) => t.id != id).toList()),
        )),
        isA<IpoRealisedUnavailable>(),
      );
      expect(
        read((
          b.$1,
          b.$2.copyWith(
            txs: b.$2.txs.map((t) => t.id == id ? t.copyWith(accountId: 'wallet') : t).toList(),
          ),
        )),
        isA<IpoRealisedUnavailable>(),
      );
    }
  });
  test('invalid date, quantity, final cost, unrelated damage and ambiguous identity unavailable', () {
    final b = sample().book();
    final app = b.$1.ipos.single;
    for (final last in [
      app.events.last.copyWith(quantity: null),
      app.events.last.copyWith(quantity: 'bad'),
      app.events.last.copyWith(quantity: '0'),
      app.events.last.copyWith(quantity: '31'),
      app.events.last.copyWith(quantity: '30'),
      app.events.last.copyWith(at: 0),
    ]) {
      expect(
        read((
          b.$1.copyWith(
            ipos: [
              app.copyWith(events: [...app.events.take(3), last]),
            ],
          ),
          b.$2,
        )),
        isA<IpoRealisedUnavailable>(),
      );
    }
    expect(
      read((
        b.$1.copyWith(
          ipos: [
            app.copyWith(events: [...app.events, app.events[1]]),
          ],
        ),
        b.$2,
      )),
      isA<IpoRealisedUnavailable>(),
    );
    expect(
      read((
        b.$1.copyWith(instruments: [...b.$1.instruments, Fixture.stock]),
        b.$2,
      )),
      isA<IpoRealisedUnavailable>(),
    );
    expect(
      read((
        b.$1.copyWith(
          platforms: [Fixture.platform.copyWith(mfAccountId: 'missing')],
        ),
        b.$2,
      )),
      isA<IpoRealisedUnavailable>(),
    );
    expect(read(b, 'f'), isA<IpoRealisedUnavailable>());
    expect(read(b, 'missing'), isA<IpoRealisedUnavailable>());
  });
  test(
    'otherwise valid duplicate event identity refuses ambiguous attribution',
    () {
      final b = sample().book();
      final app = b.$1.ipos.single;
      final old = app.events[2];
      final duplicate = IpoEvent(
        id: 'first',
        kind: old.kind,
        at: old.at,
        seq: old.seq,
        amountPaise: old.amountPaise,
        quantity: old.quantity,
      );
      final next = (
        b.$1.copyWith(
          ipos: [
            app.copyWith(
              events: [app.events[0], app.events[1], duplicate, app.events[3]],
            ),
          ],
        ),
        b.$2,
      );
      expect(InvestmentLedger.validate(next.$1, next.$2), isEmpty);
      expect(read(next), isA<IpoRealisedUnavailable>());
    },
  );
  test('valid empty and no-sale app ready, invalid closed app unavailable', () {
    expect(ready(Fixture().initial).sales, isEmpty);
    final f = IpoFixture()
      ..apply(1, 1000)
      ..allot('held', 2, '10', 1000);
    expect(ready(f.book()).sales, isEmpty);
    expect(read(f.book(closed: true)), isA<IpoRealisedUnavailable>());
  });
  test(
    'validator overflow and unchecked wrapped sale-cost relation unavailable',
    () {
      final f = IpoFixture()
        ..apply(1, 0x7fffffffffffffff)
        ..apply(2, 1, id: 'extra');
      expect(read(f.book()), isA<IpoRealisedUnavailable>());
      final g = IpoFixture()
        ..apply(1, 1)
        ..allot('held', 2, '1', 1)
        ..sale('sale', 3, '1', 1, 0);
      final b = g.book();
      final app = b.$1.ipos.single;
      final wrapped = (
        b.$1.copyWith(
          ipos: [
            app.copyWith(
              events: [
                ...app.events.take(2),
                app.events.last.copyWith(pnlTxId: 'pnl'),
              ],
            ),
          ],
        ),
        b.$2.copyWith(
          txs: [
            ...b.$2.txs.where((t) => t.id != 'sale'),
            tx('sale', TxType.transfer, 3, -0x8000000000000000, to: 'wallet'),
            tx('pnl', TxType.income, 3, 0x7fffffffffffffff),
          ],
        ),
      );
      expect(InvestmentLedger.validate(wrapped.$1, wrapped.$2), isEmpty);
      expect(read(wrapped), isA<IpoRealisedUnavailable>());
    },
  );
  test('immutable output and canonical input preservation', () {
    final b = sample().book();
    final events = List<IpoEvent>.of(b.$1.ipos.single.events);
    final entries = List<Tx>.of(b.$2.txs);
    final r = ready(b);
    expect(r.sales.clear, throwsUnsupportedError);
    expect(r.adjustments.clear, throwsUnsupportedError);
    expect(
      () => r.sales.single.dateAllocations.clear(),
      throwsUnsupportedError,
    );
    expect(() => r.sales.single.entryIds.clear(), throwsUnsupportedError);
    expect(b.$1.ipos.single.events, events);
    expect(b.$2.txs, entries);
  });
}
