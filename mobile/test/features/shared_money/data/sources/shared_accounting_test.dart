// 0.6 F4 accounting (PLAN §3, §10 tests 7–16) through the real repository and store.atomic on a synthetic ledger.
// Invariants: the bank moves by the full amount paid; only your share is spending; the rest is a receivable on
// the app account; settlements and loans are transfers and only move the receivable.
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/core/utils/dates.dart';
import 'package:orbit/core/utils/preconditions.dart';
import 'package:orbit/features/shared_money/data/sources/sources_guard.dart';
import 'package:orbit/features/shared_money/data/sources/sources_repository.dart';
import 'package:orbit/features/shared_money/domain/sources/sources_engine.dart';
import 'package:orbit/features/shared_money/domain/sources/sources_model.dart';
import 'package:orbit/features/shared_money/domain/sources/split_engine.dart';
import 'package:orbit/features/shared_money/presentation/sources/sources_ui.dart';
import 'package:orbit/shared/ledger/data/ledger_store.dart';
import 'package:orbit/shared/ledger/domain/entry_write_request.dart';
import 'package:orbit/shared/ledger/domain/ledger_view.dart';
import 'package:orbit/shared/ledger/domain/models.dart';

import '../../../../support/ledger_fixture.dart';

const _sk = Account(id: 'sk', name: 'Splitkaro', groupId: 'g', currency: 'INR', hidden: false, sortOrder: 3);
const _trip = Account(id: 'trip', name: 'Trip fund', groupId: 'g', currency: 'INR', hidden: false, sortOrder: 4);
const _asha = Counterparty(id: 'asha', name: 'Friend A');
const _ravi = Counterparty(id: 'ravi', name: 'Friend B');
const _meera = Counterparty(id: 'meera', name: 'Friend C');
const _flat = Counterparty(id: 'flat', source: SourceKind.splitkaro, name: 'Flat', group: true);
final _tripGroup = Counterparty(id: 'tg', source: SourceKind.account('trip'), name: 'Trip', group: true);
final _day = LocalDate.fromEpochMs(Fx.now).epochDay - 1;
const _shared = 'sk';

void main() {
  late TestLedger l;
  late SourcesRepository repo;
  var n = 0;

  setUp(() async {
    final base = Fx.ledger(txs: const []);
    l = await TestLedger.open(data: base.copyWith(accounts: [...base.accounts, _sk, _trip]));
    l.store.guards = CompositeGuards([SourcesGuards(l.db)]);
    n = 0;
    repo = SourcesRepository(l.store, newId: () => 'e${++n}', clock: () => Fx.now);
    expect(
      await repo.saveRecords(
        0,
        (s) => s.copyWith(
          bindings: const [SourceBinding(kind: SourceKind.splitkaro, accountId: 'sk')],
          counterparties: [_asha, _ravi, _meera, _flat, _tripGroup],
          members: const [
            GroupMember(groupId: 'flat', counterpartyId: 'asha'),
            GroupMember(groupId: 'flat', counterpartyId: 'ravi'),
            GroupMember(groupId: 'flat', counterpartyId: 'meera'),
          ],
        ),
      ),
      isNull,
    );
  });
  tearDown(() => l.close());

  Future<OrbitData> data() => l.dao.snapshot();
  Future<int> balanceOf(String account) async {
    var b = 0;
    for (final t in (await data()).txs) {
      if (t.type == TxType.expense && t.accountId == account) b -= t.amount;
      if (t.type == TxType.income && t.accountId == account) b += t.amount;
      if (t.type == TxType.transfer) {
        if (t.accountId == account) b -= t.amount;
        if (t.toAccountId == account) b += t.toAmount ?? t.amount;
      }
    }
    return b;
  }

  /// Stats' own spending rule (LedgerView.flowOf) over every live entry.
  Future<int> spending() async {
    final d = await data();
    final view = LedgerView(accounts: d.accounts, categories: d.categories, txs: d.txs, currencies: d.currencies);
    return d.txs.fold<int>(0, (a, t) => a + view.flowOf(t, lump: false).expense);
  }

  Future<int> income() async {
    final d = await data();
    final view = LedgerView(accounts: d.accounts, categories: d.categories, txs: d.txs, currencies: d.currencies);
    return d.txs.fold<int>(0, (a, t) => a + view.flowOf(t, lump: false).income);
  }

  Future<Map<String?, int>> people() async {
    final s = await repo.load();
    return {
      for (final b in SourcesEngine.balances(s, ledger: await data())) b.counterpartyId: b.amount,
    };
  }

  (SourceBill, BillSplit) build(
    String id,
    int total,
    List<(String?, int)> who, {
    SplitMethod method = SplitMethod.equal,
    String? payer,
    String? group,
    SourceKind source = SourceKind.splitkaro,
    SourceBill? previous,
  }) => SourcesEngine.splitBill(
    id: id,
    source: source,
    title: 'Dinner',
    date: _day,
    currency: 'INR',
    total: total,
    method: method,
    participants: who,
    payer: payer,
    groupId: group,
    categoryId: 'food',
    bankAccountId: payer == null ? 'bank' : null,
    previous: previous,
  );

  Future<AtomicResult> save((SourceBill, BillSplit) b, {Map<EntryRole, String> adopt = const {}}) =>
      repo.applySplitBill(0, b.$1, b.$2, adopt: adopt);

  test('Splitkaro is bound to the owner\'s account; no second account is made', () async {
    final s = await repo.load();
    expect(s.accountOf(SourceKind.splitkaro), _shared);
    expect((await data()).accounts.where((a) => a.name == 'Splitkaro'), hasLength(1));
  });

  Future<int> unaccounted([SourceKind k = SourceKind.splitkaro]) async =>
      SourcesEngine.reconcile(await repo.load(), k, await balanceOf(_shared), ledger: await data()).unassigned;

  Future<String?> assign(String to, int amount, {bool? theyOweMe}) => repo.assign(
    0,
    source: SourceKind.splitkaro,
    counterpartyId: to,
    amount: amount,
    date: _day,
    theyOweMe: theyOweMe,
  );

  test('a direct expense into a shared account lands on Unaccounted; assign moves it, any amount', () async {
    final direct = Fx.tx('direct', amount: 30000, account: _shared);
    expect(await l.store.submitEntry(SingleEntry(direct), expectedDatasetGeneration: 0), isNot(isA<EntryFailed>()));
    await l.settle();
    expect(await unaccounted(), -30000);
    expect(await people(), isEmpty);

    expect(await assign('asha', 10000), isNull);
    expect(await people(), {'asha': -10000});
    expect(await unaccounted(), -20000);
    expect((await data()).txs.map((t) => t.id), ['direct'], reason: 'an assignment writes no ledger entry');

    // A group takes an assignment without any member split.
    expect(await assign('flat', 5000), isNull);
    expect(await people(), {'asha': -10000, 'flat': -5000});

    expect(await assign('tg', 100), isNotNull, reason: 'a group of another shared account');
    expect(await unaccounted(), -15000);

    // §18.14 owner: "Allow, go negative". Unaccounted −150, assign 200 to Ravi → Unaccounted +50 the other way.
    expect(await assign('ravi', 20000), isNull);
    expect(await people(), {'asha': -10000, 'flat': -5000, 'ravi': -20000});
    expect(await unaccounted(), 5000);
    expect((await data()).txs.map((t) => t.id), ['direct']);
  });

  test('from a zero Unaccounted, an assignment takes the direction you choose', () async {
    expect(await unaccounted(), 0);
    expect(await assign('asha', 4000), 'Choose who owes whom.');
    expect(await assign('asha', 4000, theyOweMe: true), isNull);
    expect(await assign('ravi', 1000, theyOweMe: false), isNull);
    expect(await people(), {'asha': 4000, 'ravi': -1000});
    expect(await unaccounted(), -3000);
  });

  test('every income and expense entry a shared record writes has a category', () async {
    await save(build('b1', 240000, const [(null, 1), ('asha', 1), ('ravi', 1)], group: 'flat'));
    await save(build('b2', 100000, const [(null, 1), ('asha', 1)], payer: 'asha'));
    await save(build('b3', 90000, const [('asha', 1), ('ravi', 2)], method: SplitMethod.shares));
    final lent = SourcesEngine.manual(
      id: 'm1',
      source: SourceKind.splitkaro,
      kind: BillKind.money,
      counterpartyId: 'ravi',
      title: 'Lent',
      date: _day,
      currency: 'INR',
      paid: 50000,
      owed: 0,
      bankAccountId: 'bank',
    );
    expect(await repo.applyBill(0, lent), isA<Saved>());
    final flows = (await data()).txs.where((t) => t.type != TxType.transfer).toList();
    expect(flows, isNotEmpty);
    for (final t in flows) {
      expect(t.categoryId, isNotNull, reason: '${t.id} has no category');
      expect(t.categoryId!.trim(), isNotEmpty);
    }
  });

  test('7: I paid 2,400 split equally by three → bank −2,400, receivable +1,600, spending 800', () async {
    final r = await save(build('b1', 240000, const [(null, 1), ('asha', 1), ('ravi', 1)], group: 'flat'));
    expect(r, isA<Saved>());
    expect(await balanceOf('bank'), -240000);
    expect(await balanceOf(_shared), 160000);
    expect(await spending(), 80000);
    expect(await income(), 0);
    // A group bill is between me and the group; member shares are informational.
    expect(await people(), {'flat': 160000});
    final share = (await data()).txs.singleWhere((t) => t.type == TxType.expense);
    expect([share.accountId, share.amount, share.categoryId], [_shared, 80000, 'food']);
  });

  test('8: I paid but am not a participant → no expense, app account +T', () async {
    expect(await save(build('b1', 90000, const [('asha', 1), ('ravi', 2)], method: SplitMethod.shares)), isA<Saved>());
    expect(await balanceOf('bank'), -90000);
    expect(await balanceOf(_shared), 90000);
    expect(await spending(), 0);
    expect((await data()).txs.where((t) => t.type == TxType.expense), isEmpty);
    expect(await people(), {'asha': 30000, 'ravi': 60000});
  });

  test('9: someone else paid → bank unchanged, spending = my share, I owe the payer', () async {
    final b = build('b1', 100000, const [(null, 1), ('asha', 1), ('ravi', 1)], payer: 'asha');
    expect([b.$1.paid, b.$1.owed, b.$1.counterpartyId], [0, 33334, 'asha']);
    expect(await save(b), isA<Saved>());
    expect(await balanceOf('bank'), 0);
    expect(await spending(), 33334);
    expect(await balanceOf(_shared), -33334);
    expect(await people(), {'asha': -33334});
    expect(
      () => build('b2', 100000, const [('asha', 1), ('ravi', 1)], payer: 'asha'),
      throwsA(isA<RuleViolation>().having((e) => e.message, 'message', SourcesEngine.notParticipant)),
    );
  });

  test('payer as participant both ways gives the same your-side numbers', () async {
    final with_ = build('b1', 90000, const [(null, 1), ('asha', 1), ('ravi', 1)], payer: 'asha');
    final without = build('b2', 90000, const [(null, 1), ('ravi', 2)], payer: 'asha', method: SplitMethod.shares);
    expect([with_.$1.owed, without.$1.owed], [30000, 30000]);
    expect(await save(with_), isA<Saved>());
    expect(await save(without), isA<Saved>());
    expect(await people(), {'asha': -60000});
  });

  test('10: lend and borrow are transfers only', () async {
    final lent = SourcesEngine.manual(
      id: 'm1',
      source: SourceKind.splitkaro,
      kind: BillKind.money,
      counterpartyId: 'asha',
      title: 'Lent',
      date: _day,
      currency: 'INR',
      paid: 50000,
      owed: 0,
      bankAccountId: 'bank',
    );
    final borrowed = SourcesEngine.manual(
      id: 'm2',
      source: SourceKind.splitkaro,
      kind: BillKind.money,
      counterpartyId: 'ravi',
      title: 'Borrowed',
      date: _day,
      currency: 'INR',
      paid: 0,
      owed: 20000,
      bankAccountId: 'bank',
    );
    expect(await repo.applyBill(0, lent), isA<Saved>());
    expect(await repo.applyBill(0, borrowed), isA<Saved>());
    expect(await balanceOf('bank'), -30000);
    expect(await balanceOf(_shared), 30000);
    expect([await spending(), await income()], [0, 0]);
    expect(await people(), {'asha': 50000, 'ravi': -20000});
  });

  test('11: settle up full and partial moves only the receivable', () async {
    await save(build('b1', 240000, const [(null, 1), ('asha', 1), ('ravi', 1)]));
    final before = await spending();
    SourceBill settle(String id, String who, int amount) => SourcesEngine.manual(
      id: id,
      source: SourceKind.splitkaro,
      kind: BillKind.money,
      counterpartyId: who,
      title: 'Settle up',
      date: _day,
      currency: 'INR',
      paid: 0,
      owed: amount,
      bankAccountId: 'bank',
    );
    expect(await repo.applyBill(0, settle('s1', 'asha', 80000)), isA<Saved>());
    expect(await repo.applyBill(0, settle('s2', 'ravi', 30000)), isA<Saved>());
    expect(await people(), {'ravi': 50000});
    expect(await balanceOf(_shared), 50000);
    expect(await balanceOf('bank'), -240000 + 110000);
    expect(await spending(), before);
    expect(await income(), 0);
  });

  test('12: a group member left out keeps their balance; duplicate participant refused', () async {
    // Flat = Asha, Ravi, Meera; Meera excluded.
    await save(build('b1', 90000, const [(null, 1), ('asha', 1), ('ravi', 1)], group: 'flat'));
    expect(await people(), {'flat': 60000});
    expect(
      () => build('b2', 90000, const [(null, 1), ('asha', 1), ('asha', 1)]),
      throwsA(isA<RuleViolation>()),
    );
    expect(() => build('b2', 90000, const [(null, 1)]), throwsA(isA<RuleViolation>()));
  });

  test('13: edit amount, split and payer rewrites only what changed; stale edit refused; delete trashes', () async {
    final first = build('b1', 90000, const [(null, 1), ('asha', 1), ('ravi', 1)]);
    expect(await save(first), isA<Saved>());
    final ids = {for (final t in (await data()).txs) t.type: t.id};

    // Same total, different split: only the own-share expense changes (the transfer stays as it is).
    final reSplit = build(
      'b1',
      90000,
      const [(null, 1), ('asha', 2), ('ravi', 3)],
      method: SplitMethod.shares,
      previous: first.$1,
    );
    expect(await save(reSplit), isA<Saved>());
    final after = {for (final t in (await data()).txs) t.type: t};
    expect(after[TxType.transfer]!.id, ids[TxType.transfer]);
    expect(after[TxType.expense]!.id, ids[TxType.expense]);
    expect(after[TxType.expense]!.amount, 15000);
    expect(await people(), {'asha': 30000, 'ravi': 45000});

    // A second screen still holding the first version cannot overwrite the newer one.
    final stale = build('b1', 60000, const [(null, 1), ('asha', 1)], previous: first.$1);
    expect(await save(stale), isA<Refused>());

    // Payer changes to Asha: the transfer goes away (to the bin), the expense becomes my share of her bill.
    final payerChanged = build(
      'b1',
      90000,
      const [(null, 1), ('asha', 1), ('ravi', 1)],
      payer: 'asha',
      previous: reSplit.$1,
    );
    expect(await save(payerChanged), isA<Saved>());
    expect(await balanceOf('bank'), 0);
    expect(await spending(), 30000);
    expect(await people(), {'asha': -30000});

    // Deleting from a screen that still shows the first version is refused too.
    expect(await repo.applyManual(0, SourcesEngine.deleted(first.$1)), isA<Refused>());

    // Delete: entries to the bin, balances back to zero, record kept.
    final stored = (await repo.load()).bill('b1')!;
    expect(await repo.applyBill(0, SourcesEngine.deleted(stored)), isA<Saved>());
    expect((await data()).txs, isEmpty);
    expect(await people(), isEmpty);
    expect((await repo.load()).splitOf('b1'), isNotNull);
  });

  test(
    '14: Stats spending equals your shares; transfers never spending; transfer-as-expense account refused',
    () async {
      await save(build('b1', 240000, const [(null, 1), ('asha', 1), ('ravi', 1)]));
      await save(build('b2', 100000, const [(null, 1), ('asha', 1)], payer: 'asha'));
      final s = await repo.load();
      final shares = s.splits.fold(0, (a, x) => a + x.myShare);
      expect(await spending(), shares);
      final d = await data();
      final flagged = d.accounts.map((a) => a.id == _shared ? a.copyWith(transferAsExpense: true) : a).toList();
      expect(
        () => SourcesEngine.validate(s, d.copyWith(accounts: flagged)),
        throwsA(isA<RuleViolation>()),
      );
    },
  );

  test('15: "Split this expense" adopts the typed expense; spending drops to the share', () async {
    final typed = Fx.tx('typed', amount: 90000, account: 'bank');
    expect(await l.store.submitEntry(SingleEntry(typed), expectedDatasetGeneration: 0), isNot(isA<EntryFailed>()));
    await l.settle();
    expect(await spending(), 90000);
    final b = build('b1', 90000, const [(null, 1), ('asha', 1), ('ravi', 1)]);
    expect(await save(b, adopt: const {EntryRole.paidTransfer: 'typed'}), isA<Saved>());
    final adopted = (await data()).txs.singleWhere((t) => t.id == 'typed');
    expect(
      [adopted.type, adopted.accountId, adopted.toAccountId, adopted.amount],
      [TxType.transfer, 'bank', _shared, 90000],
    );
    expect(await spending(), 30000);
    expect(await balanceOf('bank'), -90000);
  });

  test('16: a group of another shared account refused; Splitwise bills cannot be made by hand', () async {
    final mixed = build('b1', 90000, const [(null, 1), ('asha', 1), ('ravi', 1)], group: 'tg');
    expect(await save(mixed), isA<Refused>());
    expect(
      () => build('b2', 1000, const [(null, 1), ('x', 1)], source: SourceKind.splitwise),
      throwsA(isA<RuleViolation>()),
    );
  });

  test('a split that does not match its bill is refused on write', () async {
    final (bill, split) = build('b1', 90000, const [(null, 1), ('asha', 1), ('ravi', 1)]);
    final tampered = BillSplit(
      billId: 'b1',
      method: split.method,
      participants: const [
        SplitShare(who: null, input: 1, share: 30000),
        SplitShare(who: 'asha', input: 1, share: 50000),
        SplitShare(who: 'ravi', input: 1, share: 10000),
      ],
    );
    expect(await repo.applySplitBill(0, bill, tampered), isA<Refused>());
    expect((await data()).txs, isEmpty);
  });

  test('groups: members are people (any), once each', () async {
    Future<String?> members(List<GroupMember> m) => repo.saveRecords(0, (s) => s.copyWith(members: m));
    expect(await members(const [GroupMember(groupId: 'flat', counterpartyId: 'tg')]), isNotNull);
    expect(await members(const [GroupMember(groupId: 'asha', counterpartyId: 'ravi')]), isNotNull);
    expect(await members(const [GroupMember(groupId: 'flat', counterpartyId: 'flat')]), isNotNull);
    expect(await members(const [GroupMember(groupId: 'flat', counterpartyId: 'asha')]), isNull);
  });

  test('UI actions: add person with duplicate-name check, group with members, archive keeps history', () async {
    expect(
      await SharedMoneyActions.addParty(
        l.store,
        0,
        const Counterparty(id: 'p9', name: ' friend a '),
      ),
      SharedMoneyActions.duplicateName,
    );
    expect(
      await SharedMoneyActions.addParty(
        l.store,
        0,
        const Counterparty(id: 'p9', name: 'Friend A'),
        allowDuplicate: true,
      ),
      isNull,
    );
    expect(
      await SharedMoneyActions.addParty(
        l.store,
        0,
        const Counterparty(id: 'g2', source: SourceKind.splitkaro, name: 'Trip', group: true),
        members: const ['asha', 'ravi'],
      ),
      isNull,
    );
    var s = await repo.load();
    expect(s.membersOf('g2').map((c) => c.id), ['asha', 'ravi']);
    expect(await SharedMoneyActions.editParty(l.store, 0, 'g2', name: 'Trip', members: const ['ravi']), isNull);
    s = await repo.load();
    expect(s.membersOf('g2').map((c) => c.id), ['ravi']);
    await save(build('b1', 20000, const [(null, 1), ('asha', 1)]));
    expect(await SharedMoneyActions.archive(l.store, 0, 'asha'), isNull);
    expect(await people(), {'asha': 10000});
    expect(
      await SharedMoneyActions.addParty(
        l.store,
        0,
        const Counterparty(id: 'sw1', source: SourceKind.splitwise, name: 'X', group: true),
      ),
      isNotNull,
    );
  });
}
