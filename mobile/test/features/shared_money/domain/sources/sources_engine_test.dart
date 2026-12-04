// F5 sources engine: PLAN.md §2 rows, the acceptance numbers and examples A–G, on synthetic data.
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/core/utils/preconditions.dart';
import 'package:orbit/features/shared_money/domain/sources/sources_engine.dart';
import 'package:orbit/features/shared_money/domain/sources/sources_model.dart';
import 'package:orbit/features/shared_money/domain/sources/splitwise_parser.dart';
import 'package:orbit/shared/ledger/domain/models.dart';

import '../../sources_test_kit.dart';

void main() {
  final oct12 = day(2026, 10, 12), nov2 = day(2026, 11, 2);
  const rahul = Counterparty(id: 'cp-rahul', name: 'Test friend', externalId: 'user:2');
  const flat = Counterparty(id: 'cp-flat', source: SourceKind.splitkaro, name: 'Flat', group: true);
  const lender = Counterparty(id: 'cp-loan', name: 'Test friend');
  const base = SourcesSnapshot(bindings: bindings, counterparties: [rahul, flat, lender]);
  var n = 0;
  String newId(String p) => '$p-${++n}';
  void rejects(void Function() f) => expect(f, throwsA(isA<RuleViolation>()));

  ImportedBill incoming(
    String id,
    String version, {
    int paid = 0,
    int owed = 60000,
    int total = 240000,
    BillKind kind = BillKind.bill,
    int? date,
    bool deleted = false,
    String currency = 'INR',
    String? cp = 'user:2',
  }) => ImportedBill(
    externalId: id,
    remoteVersion: version,
    kind: kind,
    title: 'Dinner',
    date: date ?? oct12,
    currency: currency,
    total: total,
    paid: paid,
    owed: owed,
    counterpartyExternalId: cp,
    deleted: deleted,
  );
  SplitwiseRead read(List<ImportedBill> bills) =>
      SplitwiseRead(myUserId: '1', parties: const [], bills: bills, problems: const []);

  /// Sync, then accept the open item for [externalId] with [c].
  void accept(World w, String externalId, [AcceptChoices c = const AcceptChoices()]) {
    final item = w.snapshot.reviews.lastWhere(
      (r) => r.incoming.externalId == externalId && r.state == ReviewState.open,
    );
    final bill = SourcesEngine.acceptedBill(w.snapshot, item, c, accountCurrency: 'INR', newId: newId);
    w.apply(SourcesEngine.plan(w.snapshot, bill, w.txs, adopt: c.adopt, paidTransferChoice: c.paidTransferChoice));
    w.snapshot = w.snapshot.copyWith(
      reviews: [for (final r in w.snapshot.reviews) r.id == item.id ? r.withState(ReviewState.accepted) : r],
    );
    SourcesEngine.validate(w.snapshot, ledger(w.txs));
  }

  void sync(World w, List<ImportedBill> bills) =>
      w.snapshot = SourcesEngine.sync(w.snapshot, read(bills), accountCurrency: 'INR', newId: newId).snapshot;

  group('§2 rows', () {
    SourceBill b(BillKind k, int paid, int owed, {SourceKind s = SourceKind.splitkaro}) => SourceBill(
      id: 'b',
      source: s,
      externalId: 'b',
      kind: k,
      counterpartyId: null,
      title: 't',
      date: oct12,
      currency: 'INR',
      total: paid + owed,
      paid: paid,
      owed: owed,
      revision: 1,
      bankAccountId: 'hdfc',
    );
    String rows(SourceBill bill) => SourcesEngine.entriesFor(
      bill,
      'splitkaro',
    ).map((e) => '${e.role.code} ${e.type} ${e.accountId}>${e.toAccountId} ${e.amount}').join('; ');

    test('friend paid: one expense from the source', () {
      expect(rows(b(BillKind.bill, 0, 100000)), 'ownShare expense splitkaro>null 100000');
    });
    test('I paid (option B): transfer in + own share', () {
      expect(
        rows(b(BillKind.bill, 300000, 100000)),
        'paidTransfer transfer hdfc>splitkaro 300000; ownShare expense splitkaro>null 100000',
      );
    });
    test('repay / receive / lend / get back are transfers only', () {
      expect(rows(b(BillKind.money, 100000, 0)), 'moneyOut transfer hdfc>splitkaro 100000');
      expect(rows(b(BillKind.money, 0, 200000)), 'moneyIn transfer splitkaro>hdfc 200000');
    });
    test('a bank account is required whenever money moves through one', () {
      rejects(
        () => SourcesEngine.entriesFor(b(BillKind.bill, 300000, 100000).copyWith(bankAccountId: null), 'splitkaro'),
      );
      rejects(
        () => SourcesEngine.entriesFor(b(BillKind.money, 0, 100).copyWith(bankAccountId: 'splitkaro'), 'splitkaro'),
      );
      expect(
        SourcesEngine.entriesFor(b(BillKind.bill, 0, 100).copyWith(bankAccountId: null), 'splitkaro'),
        hasLength(1),
      );
    });
  });

  test('acceptance: I paid 3,000, share 1,000, two receipts → Bank −1,000, S 0, exactly one 1,000 expense; repeats change nothing', () {
    final w = World(base, []);
    sync(w, [incoming('100', 'v1', paid: 300000, owed: 100000, total: 300000)]);
    accept(w, '100', const AcceptChoices(bankAccountId: 'hdfc', categoryId: 'food'));
    expect((w.balance('hdfc'), w.balance('splitwise')), (-300000, 200000));
    for (final id in ['101', '102']) {
      sync(w, [incoming(id, 'v1', kind: BillKind.money, paid: 0, owed: 100000, total: 100000)]);
      expect(w.snapshot.reviews.last.kind, ReviewKind.settlement);
      accept(w, id, const AcceptChoices(bankAccountId: 'hdfc'));
    }
    expect((w.balance('hdfc'), w.balance('splitwise')), (-100000, 0));
    expect(w.expenses.map((t) => t.amount), [100000]);

    // Syncing the same versions again adds nothing; re-planning an accepted bill changes nothing.
    final before = (w.snapshot, w.txs.length);
    sync(w, [incoming('100', 'v1', paid: 300000, owed: 100000, total: 300000)]);
    expect(w.snapshot, before.$1);
    final bill = w.snapshot.billByExternal(SourceKind.splitwise, '100')!;
    expect(SourcesEngine.plan(w.snapshot, bill, w.txs).changes, isEmpty);
    expect(SourcesEngine.balances(w.snapshot), isEmpty);
  });

  test('example A: friend paid → review "new", expense 600 from Splitwise, Rahul you owe 600', () {
    final w = World(base, []);
    sync(w, [incoming('1', 'v1')]);
    expect(w.snapshot.reviews.single.kind, ReviewKind.newBill);
    expect(SourcesEngine.isSimple(w.snapshot, w.snapshot.reviews.single), isTrue);
    accept(w, '1', const AcceptChoices(categoryId: 'food'));
    expect(w.expenses.single.accountId, 'splitwise');
    expect(w.expenses.single.categoryId, 'food');
    expect(SourcesEngine.balances(w.snapshot), const [
      CounterpartyBalance(source: SourceKind.splitwise, counterpartyId: 'cp-rahul', currency: 'INR', amount: -60000),
    ]);
  });

  test('example B: adopting the existing HDFC expense converts it; nothing counted twice', () {
    final w = World(base, [tx('old', TxType.expense, 'hdfc', 300000, nov2, category: 'food')]);
    sync(w, [incoming('2', 'v1', paid: 300000, owed: 100000, total: 300000, date: nov2)]);
    final found = SourcesEngine.candidates(w.snapshot, w.txs, type: TxType.expense, amount: 300000, date: nov2);
    expect(found.map((t) => t.id), ['old']);
    expect(SourcesEngine.isSimple(w.snapshot, w.snapshot.reviews.single), isFalse);
    accept(
      w,
      '2',
      const AcceptChoices(bankAccountId: 'hdfc', categoryId: 'food', adopt: {EntryRole.paidTransfer: 'old'}),
    );
    final old = w.txs.firstWhere((t) => t.id == 'old');
    expect((old.type, old.accountId, old.toAccountId, old.amount), (TxType.transfer, 'hdfc', 'splitwise', 300000));
    expect(w.expenses.map((t) => (t.accountId, t.amount)), [('splitwise', 100000)]);
    expect(w.balance('hdfc'), -300000);
    // A linked entry is no longer offered as a candidate.
    expect(SourcesEngine.candidates(w.snapshot, w.txs, type: TxType.transfer, amount: 300000, date: nov2), isEmpty);
  });

  test('example C: a late bill keeps its own date; a private month moves only your copy', () {
    final w = World(base, []);
    sync(w, [incoming('3', 'v1', date: day(2026, 10, 28))]);
    accept(w, '3', AcceptChoices(privateDate: day(2026, 11, 1)));
    final b = w.snapshot.billByExternal(SourceKind.splitwise, '3')!;
    expect((b.date, b.entryDate), (day(2026, 10, 28), day(2026, 11, 1)));
    expect(w.expenses.single.date, ms(day(2026, 11, 1)));
  });

  test('example D: an edit keeps your October date and Travel category; the one expense becomes 3,500', () {
    final w = World(base, []);
    sync(w, [incoming('4', 'v1', owed: 300000, total: 900000, date: nov2)]);
    accept(w, '4', AcceptChoices(categoryId: 'travel', privateDate: day(2026, 10, 31)));
    final id = w.expenses.single.id;
    sync(w, [incoming('4', 'v2', owed: 350000, total: 1050000, date: nov2)]);
    final item = w.snapshot.reviews.last;
    expect(item.kind, ReviewKind.edited);
    expect(SourcesEngine.isSimple(w.snapshot, item), isFalse, reason: 'a private month is in the way');
    accept(w, '4');
    expect(w.expenses.single.id, id);
    expect(
      (w.expenses.single.amount, w.expenses.single.categoryId, w.expenses.single.date),
      (350000, 'travel', ms(day(2026, 10, 31))),
    );
    expect(w.snapshot.billByExternal(SourceKind.splitwise, '4')!.revision, 2);
  });

  group('example E: a bill you paid is deleted', () {
    World paidBill() {
      final w = World(base, []);
      sync(w, [incoming('5', 'v1', paid: 300000, owed: 100000, total: 300000)]);
      accept(w, '5', const AcceptChoices(bankAccountId: 'hdfc', categoryId: 'food'));
      sync(w, [incoming('5', 'v2', paid: 300000, owed: 100000, total: 300000, deleted: true)]);
      expect(w.snapshot.reviews.last.kind, ReviewKind.deleted);
      return w;
    }

    test('nothing happens until you choose', () {
      final w = paidBill();
      rejects(() => accept(w, '5'));
    });
    test('turn back into an HDFC expense', () {
      final w = paidBill();
      accept(w, '5', const AcceptChoices(paidTransferChoice: PaidTransferChoice.turnBackIntoExpense));
      expect(w.expenses.map((t) => (t.accountId, t.amount, t.categoryId)), [('hdfc', 300000, 'food')]);
      expect((w.balance('splitwise'), w.trashed.length), (0, 1));
      expect(w.snapshot.roles, isEmpty);
    });
    test('keep as owed to me', () {
      final w = paidBill();
      accept(w, '5', const AcceptChoices(paidTransferChoice: PaidTransferChoice.keepAsOwed));
      expect(w.expenses, isEmpty);
      expect(w.balance('splitwise'), 300000);
      expect(SourcesEngine.balances(w.snapshot).single.amount, 300000);
    });
    test('delete', () {
      final w = paidBill();
      accept(w, '5', const AcceptChoices(paidTransferChoice: PaidTransferChoice.delete));
      expect((w.txs.length, w.trashed.length), (0, 2));
    });
  });

  test('example F: a settlement links an existing income entry as Splitwise → HDFC', () {
    final w = World(base, [tx('inc', TxType.income, 'hdfc', 60000, day(2026, 11, 14))]);
    sync(w, [incoming('6', 'v1', kind: BillKind.money, paid: 0, owed: 60000, total: 60000, date: day(2026, 11, 14))]);
    final found = SourcesEngine.candidates(
      w.snapshot,
      w.txs,
      type: TxType.income,
      amount: 60000,
      date: day(2026, 11, 14),
    );
    accept(w, '6', AcceptChoices(bankAccountId: 'hdfc', adopt: {EntryRole.moneyIn: found.single.id}));
    final t = w.txs.single;
    expect((t.id, t.type, t.accountId, t.toAccountId), ('inc', TxType.transfer, 'splitwise', 'hdfc'));
  });

  test('example G: Splitkaro "I paid" flat bill', () {
    final w = World(base, []);
    final b = SourcesEngine.manual(
      id: 'm1',
      source: SourceKind.splitkaro,
      kind: BillKind.bill,
      counterpartyId: 'cp-flat',
      title: 'Electricity',
      date: oct12,
      currency: 'INR',
      paid: 240000,
      owed: 80000,
      categoryId: 'utilities',
      bankAccountId: 'hdfc',
    );
    w.apply(SourcesEngine.plan(w.snapshot, b, w.txs));
    SourcesEngine.validate(w.snapshot, ledger(w.txs));
    expect((w.balance('hdfc'), w.balance('splitkaro')), (-240000, 160000));
    expect(w.expenses.single.categoryId, 'utilities');
  });

  test('Borrow: lent then got back; Borrow never records spending', () {
    final w = World(base, []);
    SourceBill money(String id, int paid, int owed) => SourcesEngine.manual(
      id: id,
      source: SourceKind.borrow,
      kind: BillKind.money,
      counterpartyId: 'cp-loan',
      title: 'Loan',
      date: oct12,
      currency: 'INR',
      paid: paid,
      owed: owed,
      bankAccountId: 'hdfc',
    );
    w.apply(SourcesEngine.plan(w.snapshot, money('l1', 500000, 0), w.txs));
    expect(SourcesEngine.balances(w.snapshot).single.amount, 500000);
    w.apply(SourcesEngine.plan(w.snapshot, money('l2', 0, 500000), w.txs));
    SourcesEngine.validate(w.snapshot, ledger(w.txs));
    expect((w.balance('hdfc'), w.balance('borrow'), w.expenses.length), (0, 0, 0));
    // 0.6 F4 §18.10: Borrow works like Splitkaro, so a bill by hand is allowed; only Splitwise bills come from sync.
    rejects(
      () => SourcesEngine.manual(
        id: 'x',
        source: SourceKind.splitwise,
        kind: BillKind.bill,
        counterpartyId: 'cp-loan',
        title: '',
        date: oct12,
        currency: 'INR',
        paid: 0,
        owed: 1,
      ),
    );
    rejects(
      () => SourcesEngine.manual(
        id: 'x',
        source: SourceKind.borrow,
        kind: BillKind.money,
        counterpartyId: 'cp-loan',
        title: '',
        date: oct12,
        currency: 'INR',
        paid: 1,
        owed: 1,
      ),
    );
  });

  test('cutover: older bills are only matched; other currencies ask for the account amount', () {
    final w = World(
      base.copyWith(
        cutovers: [Cutover(source: SourceKind.splitwise, date: nov2)],
      ),
      [],
    );
    sync(w, [incoming('7', 'v1'), incoming('8', 'v1', date: nov2, currency: 'EUR', owed: 4500, total: 9000)]);
    expect(w.snapshot.reviews.map((r) => r.kind), [ReviewKind.beforeCutover, ReviewKind.needsAmount]);
    rejects(() => accept(w, '8'));
    accept(w, '8', const AcceptChoices(paid: 0, owed: 410000));
    expect(w.expenses.single.amount, 410000);
    expect(w.snapshot.billByExternal(SourceKind.splitwise, '8')!.currency, 'INR');
  });

  test('a newer version replaces the older open review item; deleted before accepting = nothing to do', () {
    final w = World(base, []);
    sync(w, [incoming('9', 'v1')]);
    sync(w, [incoming('9', 'v2', owed: 70000)]);
    expect(w.snapshot.reviews.map((r) => r.id), ['9@v2']);
    final r = SourcesEngine.sync(
      w.snapshot,
      read([incoming('10', 'v1', deleted: true)]),
      accountCurrency: 'INR',
      newId: newId,
    );
    expect(r.added, 0);
  });

  test('sync adds counterparties by Splitwise id only, never by name', () {
    final r = SourcesEngine.sync(
      base,
      const SplitwiseRead(
        myUserId: '1',
        parties: [
          SplitwiseParty(externalId: 'user:2', name: 'Renamed friend', group: false),
          SplitwiseParty(externalId: 'user:3', name: 'Test friend', group: false),
        ],
        bills: [],
        problems: [],
      ),
      accountCurrency: 'INR',
      newId: newId,
    );
    final sw = r.snapshot.counterparties.where((c) => c.externalId != null).toList();
    expect(sw.map((c) => (c.externalId, c.name)), [('user:2', 'Renamed friend'), ('user:3', 'Test friend')]);
    expect(sw.first.id, 'cp-rahul');
  });

  test('balances stay per source (D8); reconciliation shows Unassigned (D5)', () {
    final w = World(base, []);
    sync(w, [incoming('11', 'v1')]);
    accept(w, '11');
    w.apply(
      SourcesEngine.plan(
        w.snapshot,
        SourcesEngine.manual(
          id: 'l',
          source: SourceKind.borrow,
          kind: BillKind.money,
          counterpartyId: 'cp-loan',
          title: 'Loan',
          date: oct12,
          currency: 'INR',
          paid: 500000,
          owed: 0,
          bankAccountId: 'hdfc',
        ),
        w.txs,
      ),
    );
    expect(SourcesEngine.balances(w.snapshot).map((b) => (b.source, b.amount)), [
      (SourceKind.splitwise, -60000),
      (SourceKind.borrow, 500000),
    ]);
    final r = SourcesEngine.reconcile(w.snapshot, SourceKind.splitwise, -100000);
    expect((r.assigned, r.unassigned), (-60000, -40000));
  });

  test('D6: a private month moves only the own-share expense, not the bank transfer', () {
    final w = World(base, []);
    sync(w, [incoming('private', 'v1', paid: 300000, owed: 100000, total: 300000)]);
    accept(w, 'private', AcceptChoices(bankAccountId: 'hdfc', privateDate: nov2));
    expect(w.expenses.single.date, ms(nov2));
    expect(w.txs.singleWhere((t) => t.type == TxType.transfer).date, ms(oct12));
  });

  test('D4: pre-cutover bills cannot create entries; explicitly matching existing entries works', () {
    final w = World(
      base.copyWith(
        cutovers: [Cutover(source: SourceKind.splitwise, date: nov2)],
      ),
      [tx('old-share', TxType.expense, 'splitwise', 60000, oct12)],
    );
    sync(w, [incoming('old', 'v1')]);
    rejects(() => accept(w, 'old'));
    expect(w.txs, hasLength(1));
    accept(w, 'old', const AcceptChoices(adopt: {EntryRole.ownShare: 'old-share'}));
    expect(w.txs.single.id, 'old-share');
    expect(w.snapshot.roles.single.txId, 'old-share');
  });

  test('deleting an unaccepted bill removes its open suggestion', () {
    final w = World(base, []);
    sync(w, [incoming('unaccepted', 'v1')]);
    final stale = w.snapshot.reviews.single;
    sync(w, [incoming('unaccepted', 'v2', deleted: true)]);
    expect(w.snapshot.reviews, isEmpty);
    rejects(
      () => SourcesEngine.acceptedBill(w.snapshot, stale, const AcceptChoices(), accountCurrency: 'INR', newId: newId),
    );
  });

  test('reverting a remote edit cancels its open suggestion and keeps accepted history', () {
    final w = World(base, []);
    sync(w, [incoming('revert', 'v1')]);
    accept(w, 'revert');
    sync(w, [incoming('revert', 'v2', owed: 70000)]);
    expect(w.snapshot.reviews.where((r) => r.state == ReviewState.open), hasLength(1));
    sync(w, [incoming('revert', 'v3')]);
    expect(w.snapshot.reviews.map((r) => r.state), [ReviewState.accepted]);
    expect(w.expenses.single.amount, 60000);
  });

  test('accepted and skipped versions never reopen on repeated sync', () {
    final w = World(base, []);
    sync(w, [incoming('history', 'v1')]);
    accept(w, 'history');
    rejects(
      () => SourcesEngine.acceptedBill(
        w.snapshot,
        w.snapshot.reviews.single,
        const AcceptChoices(),
        accountCurrency: 'INR',
        newId: newId,
      ),
    );
    sync(w, [incoming('history', 'v2', owed: 70000)]);
    w.snapshot = w.snapshot.copyWith(reviews: [for (final r in w.snapshot.reviews) r.withState(ReviewState.skipped)]);
    sync(w, [incoming('history', 'v2', owed: 70000)]);
    expect(w.snapshot.reviews.where((r) => r.state == ReviewState.open), isEmpty);
  });

  test('a deleted bill can return and recreate the own share after review', () {
    final w = World(base, []);
    sync(w, [incoming('returns', 'v1')]);
    accept(w, 'returns');
    sync(w, [incoming('returns', 'v2', deleted: true)]);
    accept(w, 'returns');
    expect(w.expenses, isEmpty);
    sync(w, [incoming('returns', 'v3')]);
    accept(w, 'returns');
    expect(w.snapshot.bills.single.deleted, isFalse);
    expect(w.expenses.single.amount, 60000);
    expect(w.snapshot.bills.single.revision, 3);
  });

  test('deleted foreign bill needs no new currency conversion', () {
    final w = World(base, []);
    sync(w, [incoming('foreign', 'v1', currency: 'EUR', owed: 4500, total: 9000)]);
    accept(w, 'foreign', const AcceptChoices(paid: 0, owed: 410000));
    sync(w, [incoming('foreign', 'v2', currency: 'EUR', owed: 4500, total: 9000, deleted: true)]);
    accept(w, 'foreign');
    expect(w.expenses, isEmpty);
  });

  test('a payment deletion removes the transfer without a paid-bill choice', () {
    final w = World(base, []);
    sync(w, [incoming('payment', 'v1', kind: BillKind.money, paid: 60000, owed: 0, total: 60000)]);
    accept(w, 'payment', const AcceptChoices(bankAccountId: 'hdfc'));
    sync(w, [incoming('payment', 'v2', kind: BillKind.money, paid: 60000, owed: 0, total: 60000, deleted: true)]);
    accept(w, 'payment');
    expect(w.txs, isEmpty);
  });

  test('one existing entry cannot be adopted for two roles', () {
    final w = World(base, [tx('bank', TxType.expense, 'hdfc', 300000, oct12)]);
    sync(w, [incoming('double', 'v1', paid: 300000, owed: 100000, total: 300000)]);
    rejects(
      () => accept(
        w,
        'double',
        const AcceptChoices(bankAccountId: 'hdfc', adopt: {EntryRole.paidTransfer: 'bank', EntryRole.ownShare: 'bank'}),
      ),
    );
  });

  test('simple batch requires a known, active counterparty', () {
    final w = World(base.copyWith(counterparties: []), []);
    sync(w, [incoming('unknown', 'v1')]);
    expect(SourcesEngine.isSimple(w.snapshot, w.snapshot.reviews.single), isFalse);
  });

  group('validation', () {
    World accepted() {
      final w = World(base, []);
      sync(w, [incoming('12', 'v1', paid: 300000, owed: 100000, total: 300000)]);
      accept(w, '12', const AcceptChoices(bankAccountId: 'hdfc'));
      return w;
    }

    test('D11: a source account that counts transfers as spending is refused', () {
      final w = accepted();
      rejects(
        () => SourcesEngine.validate(
          w.snapshot,
          ledger(w.txs, accounts: [hdfc, account('splitwise', transferAsExpense: true), splitkaro, borrow]),
        ),
      );
    });
    test('an entry changed behind F5\'s back is caught', () {
      final w = accepted();
      final t = w.expenses.single;
      final changed = [for (final x in w.txs) x.id == t.id ? tx(t.id, TxType.expense, 'splitwise', 99, oct12) : x];
      rejects(() => SourcesEngine.validate(w.snapshot, ledger(changed)));
    });
    test('a missing entry is caught', () {
      final w = accepted();
      rejects(() => SourcesEngine.validate(w.snapshot, ledger(w.txs.where((t) => t.type != TxType.expense).toList())));
    });
    test('D7: an entry also linked by the 0.4 People records is refused', () {
      final w = accepted();
      rejects(() => SourcesEngine.validate(w.snapshot, ledger(w.txs), unavailable: {w.expenses.single.id}));
    });
    test('a bill in another currency than its account is refused', () {
      final w = accepted();
      rejects(
        () => SourcesEngine.validate(
          w.snapshot,
          ledger(
            w.txs,
            accounts: [
              hdfc,
              account('splitwise', currency: 'EUR'),
              splitkaro,
              borrow,
            ],
          ),
        ),
      );
    });
    test('a missing or cross-currency bank account is refused', () {
      final w = accepted();
      rejects(() => SourcesEngine.validate(w.snapshot, ledger(w.txs, accounts: [splitwise, splitkaro, borrow])));
      rejects(
        () => SourcesEngine.validate(
          w.snapshot,
          ledger(
            w.txs,
            accounts: [
              account('hdfc', currency: 'EUR'),
              splitwise,
              splitkaro,
              borrow,
            ],
          ),
        ),
      );
    });
    test('adopting an entry that already belongs to a bill is refused', () {
      final w = accepted();
      final taken = w.expenses.single.id;
      final b = SourcesEngine.manual(
        id: 'm',
        source: SourceKind.splitkaro,
        kind: BillKind.bill,
        counterpartyId: 'cp-flat',
        title: 'x',
        date: oct12,
        currency: 'INR',
        paid: 0,
        owed: 100000,
      );
      rejects(() => SourcesEngine.plan(w.snapshot, b, w.txs, adopt: {EntryRole.ownShare: taken}));
    });
  });

  test('D10: repeats posting into the Splitwise account are listed at cutover', () {
    const r1 = Recurring(
      id: 'r1',
      type: TxType.transfer,
      accountId: 'hdfc',
      toAccountId: 'splitwise',
      amount: 1,
      note: '',
      frequency: 'monthly',
      nextDate: 0,
      active: true,
      description: '',
    );
    const r2 = Recurring(
      id: 'r2',
      type: TxType.expense,
      accountId: 'splitkaro',
      amount: 1,
      note: '',
      frequency: 'monthly',
      nextDate: 0,
      active: true,
      description: '',
    );
    expect(SourcesEngine.repeatsIntoSource(base, const [r1, r2], SourceKind.splitwise).map((r) => r.id), ['r1']);
  });
}
