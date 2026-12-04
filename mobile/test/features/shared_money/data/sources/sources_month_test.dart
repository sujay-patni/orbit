// F5 monthly-review read model for F4: made-up records only.
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/core/utils/dates.dart';
import 'package:orbit/features/shared_money/data/sources/sources_month.dart';
import 'package:orbit/features/shared_money/data/sources/sources_repository.dart';
import 'package:orbit/features/shared_money/domain/sources/sources_model.dart';
import 'package:orbit/shared/ledger/domain/models.dart';
import 'package:orbit/shared/ledger/domain/periods.dart';

import '../../../../support/ledger_fixture.dart';

final _nov = Period(LocalDate(2026, 11, 1), LocalDate(2026, 12, 1));
final _oct = Period(LocalDate(2026, 10, 1), LocalDate(2026, 11, 1));
int _d(int month, int day) => LocalDate(2026, month, day).epochDay;

SourceBill _b(
  String id,
  SourceKind app,
  String? person,
  int day, {
  int paid = 0,
  int owed = 0,
  BillKind kind = BillKind.money,
  String currency = 'INR',
}) => SourceBill(
  id: id,
  source: app,
  externalId: id,
  kind: kind,
  counterpartyId: person,
  title: 'Synthetic $id',
  date: day,
  currency: currency,
  total: paid + owed,
  paid: paid,
  owed: owed,
  revision: 1,
);

SharedMonthLine _line(SharedMonthReady r, SourceKind app, [String currency = 'INR']) =>
    r.lines.singleWhere((l) => l.app == app && l.currency == currency);

void main() {
  final ledger = Fx.ledger();

  test('Borrow: lent then got some back — new, settled and open in the month', () {
    final s = SourcesSnapshot(
      bills: [
        _b('lent', SourceKind.borrow, 'a', _d(11, 3), paid: 500000),
        _b('back', SourceKind.borrow, 'a', _d(11, 20), owed: 200000),
      ],
    );
    final l = _line(SharedMonthReport.build(s, ledger, _nov), SourceKind.borrow);
    expect(
      (l.newToReceive, l.settledReceived, l.openToReceive, l.newToPay, l.settledPaid, l.openToPay),
      (500000, 200000, 300000, 0, 0, 0),
    );
  });

  test('Splitwise: owed in October, settled in November; each month sees its own part', () {
    final s = SourcesSnapshot(
      bills: [
        _b('dinner', SourceKind.splitwise, 'a', _d(10, 28), owed: 60000, kind: BillKind.bill),
        _b('settle', SourceKind.splitwise, 'a', _d(11, 2), paid: 60000),
      ],
    );
    final oct = _line(SharedMonthReport.build(s, ledger, _oct), SourceKind.splitwise);
    expect((oct.newToPay, oct.openToPay, oct.settledPaid), (60000, 60000, 0));
    final nov = _line(SharedMonthReport.build(s, ledger, _nov), SourceKind.splitwise);
    expect((nov.newToPay, nov.settledPaid, nov.openToPay, nov.openToReceive), (0, 60000, 0, 0));
  });

  test('paying more than owed: the extra is new money owed to you', () {
    final s = SourcesSnapshot(
      bills: [
        _b('owe', SourceKind.splitkaro, 'a', _d(11, 1), owed: 100000, kind: BillKind.bill),
        _b('pay', SourceKind.splitkaro, 'a', _d(11, 5), paid: 150000),
      ],
    );
    final l = _line(SharedMonthReport.build(s, ledger, _nov), SourceKind.splitkaro);
    expect(
      (l.newToPay, l.settledPaid, l.newToReceive, l.openToReceive, l.openToPay),
      (100000, 100000, 50000, 50000, 0),
    );
  });

  test('people, apps and currencies are never netted; later records do not count; order is fixed', () {
    final s = SourcesSnapshot(
      bills: [
        _b('a1', SourceKind.splitkaro, 'a', _d(11, 1), paid: 100000),
        _b('b1', SourceKind.splitkaro, 'b', _d(11, 1), owed: 40000),
        _b('w1', SourceKind.splitwise, 'a', _d(11, 1), owed: 30000, kind: BillKind.bill),
        _b('u1', SourceKind.splitwise, 'c', _d(11, 1), paid: 1000, currency: 'USD'),
        _b('dec', SourceKind.splitkaro, 'a', _d(12, 1), owed: 100000),
      ],
      reviews: const [],
    );
    final r = SharedMonthReport.build(s, ledger, _nov);
    expect(r.lines.map((l) => (l.app, l.currency)), [
      (SourceKind.splitwise, 'INR'),
      (SourceKind.splitwise, 'USD'),
      (SourceKind.splitkaro, 'INR'),
    ]);
    final sk = _line(r, SourceKind.splitkaro);
    expect((sk.openToReceive, sk.openToPay, sk.settledReceived, sk.settledPaid), (100000, 40000, 0, 0));
    expect(_line(r, SourceKind.splitwise).openToPay, 30000);
    expect(_line(r, SourceKind.splitwise, 'USD').openToReceive, 1000);
    expect(r.needsReview, 0);
  });

  test('D5 tags count on the entry date; open review items are the needs-review count', () {
    const sw = Account(id: 'sw', name: 'Splitwise', groupId: 'g', currency: 'INR', hidden: false, sortOrder: 2);
    final old = Fx.tx(
      'old',
      amount: 20000,
      account: 'sw',
    ).copyWith(date: LocalDate(2026, 11, 9).startOfDayEpochMs + 3600000);
    final data = Fx.ledger(txs: [old]).copyWith(accounts: [...Fx.ledger().accounts, sw]);
    final item = ReviewItem(
      id: 'x@v1',
      kind: ReviewKind.newBill,
      incoming: ImportedBill(
        externalId: 'x',
        remoteVersion: 'v1',
        kind: BillKind.bill,
        title: 't',
        date: _d(11, 9),
        currency: 'INR',
        total: 1,
        paid: 0,
        owed: 1,
        counterpartyExternalId: null,
      ),
    );
    final s = SourcesSnapshot(
      bindings: const [SourceBinding(kind: SourceKind.splitwise, accountId: 'sw')],
      counterparties: const [Counterparty(id: 'a', name: 'A', externalId: 'user:7')],
      tags: const [EntryTag(txId: 'old', counterpartyId: 'a')],
      reviews: [item, item.withState(ReviewState.skipped).copyWithId('y@v1')],
    );
    final r = SharedMonthReport.build(s, data, _nov);
    expect(_line(r, SourceKind.splitwise).newToPay, 20000);
    expect(r.needsReview, 1);
    expect(SharedMonthReport.build(s, data, _nov, ignore: {'old'}).lines, isEmpty);
  });

  test('read: one boundary read gives the same result as build on stored records', () async {
    final l = await TestLedger.open(data: Fx.ledger());
    addTearDown(l.close);
    final repo = SourcesRepository(l.store);
    expect(
      await repo.saveRecords(
        0,
        (s) => s.copyWith(
          counterparties: const [Counterparty(id: 'a', name: 'A')],
        ),
      ),
      isNull,
    );
    final r = await SharedMonthReport.read(l.runtime, _nov);
    expect(r, isA<SharedMonthReady>());
    expect((r as SharedMonthReady).lines, isEmpty);
    expect(r.period, _nov);
  });
}

extension on ReviewItem {
  ReviewItem copyWithId(String id) => ReviewItem(id: id, kind: kind, incoming: incoming, state: state);
}
