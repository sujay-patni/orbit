// F5 slice 3: SourcesRepository writes through store.atomic; SourcesGuards keeps other writers off F5's entries.
// Synthetic ledger only (accounts cash / bank from the fixture plus a synthetic Splitwise account).
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/core/utils/dates.dart';
import 'package:orbit/features/shared_money/data/sources/sources_guard.dart';
import 'package:orbit/features/shared_money/data/sources/sources_repository.dart';
import 'package:orbit/features/shared_money/domain/sources/sources_engine.dart';
import 'package:orbit/features/shared_money/domain/sources/sources_model.dart';
import 'package:orbit/shared/ledger/data/ledger_store.dart';
import 'package:orbit/shared/ledger/domain/entry_sources.dart';
import 'package:orbit/shared/ledger/domain/entry_write_request.dart';
import 'package:orbit/shared/ledger/domain/models.dart';

import '../../../../support/ledger_fixture.dart';

const _sw = Account(id: 'sw', name: 'Splitwise', groupId: 'g', currency: 'INR', hidden: false, sortOrder: 2);
const _sk = Account(id: 'sk', name: 'Splitkaro', groupId: 'g', currency: 'INR', hidden: false, sortOrder: 3);
const _friend = Counterparty(id: 'p1', name: 'Friend A', externalId: '901');
const _manualFriend = Counterparty(id: 'p2', name: 'Friend B');
final _day = LocalDate.fromEpochMs(Fx.now).epochDay - 1;

SourceBill _splitwiseBill({int paid = 300000, int owed = 100000, int revision = 1}) => SourceBill(
  id: 'b1',
  source: SourceKind.splitwise,
  externalId: 'exp-1',
  kind: BillKind.bill,
  counterpartyId: 'p1',
  title: 'Dinner',
  date: _day,
  currency: 'INR',
  total: 300000,
  paid: paid,
  owed: owed,
  revision: revision,
  remoteVersion: 'v$revision',
  categoryId: 'food',
  bankAccountId: 'bank',
);

void main() {
  late TestLedger l;
  late SourcesRepository repo;
  late SourcesGuards guard;
  var n = 0;

  setUp(() async {
    final base = Fx.ledger();
    l = await TestLedger.open(data: base.copyWith(accounts: [...base.accounts, _sw, _sk]));
    guard = SourcesGuards(l.db);
    l.store.guards = CompositeGuards([guard]);
    n = 0;
    repo = SourcesRepository(l.store, newId: () => 'new${++n}', clock: () => Fx.now);
    final setup = await repo.saveRecords(
      0,
      (s) => s.copyWith(
        bindings: const [
          SourceBinding(kind: SourceKind.splitwise, accountId: 'sw'),
          SourceBinding(kind: SourceKind.splitkaro, accountId: 'sk'),
        ],
        counterparties: const [_friend, _manualFriend],
      ),
    );
    expect(setup, isNull);
  });
  tearDown(() => l.close());

  Future<Tx> stored(String id) async => (await l.storedTxs()).firstWhere((t) => t.id == id);

  group('applyBill through store.atomic', () {
    test('option B: transfer bank → source plus own share, linked once under the splitwise source', () async {
      final r = await repo.applyBill(0, _splitwiseBill());
      expect((r as Saved).ids, ['new1', 'new2']);
      final transfer = await stored('new1'), share = await stored('new2');
      expect(
        [transfer.type, transfer.accountId, transfer.toAccountId, transfer.amount],
        [TxType.transfer, 'bank', 'sw', 300000],
      );
      expect([share.type, share.accountId, share.amount, share.categoryId], [TxType.expense, 'sw', 100000, 'food']);
      final s = await repo.load();
      expect(
        {for (final r in s.rolesOf('b1')) r.role: r.txId},
        {EntryRole.paidTransfer: 'new1', EntryRole.ownShare: 'new2'},
      );
      final (record, _) = (await l.store.sourceEntries('splitwise', 'exp-1'))!;
      expect(
        [record.revision, record.txIds],
        [
          1,
          ['new1', 'new2'],
        ],
      );

      // A double tap / retry at the same revision writes nothing.
      expect(await repo.applyBill(0, _splitwiseBill()), isA<AlreadySaved>());
      expect(await l.storedTxs(), hasLength(3));
    });

    test('manual Splitkaro record uses the shared-manual kind keyed by its own id', () async {
      final bill = SourcesEngine.manual(
        id: 'm1',
        source: SourceKind.splitkaro,
        kind: BillKind.bill,
        counterpartyId: 'p2',
        title: 'Cab',
        date: _day,
        currency: 'INR',
        paid: 0,
        owed: 25000,
        categoryId: 'food',
      );
      expect(await repo.applyBill(0, bill), isA<Saved>());
      expect((await l.store.sourceEntries(SourcesGuards.manualKind, 'm1'))!.$1.txIds, ['new1']);
      expect(await l.store.sourceEntries(SourcesGuards.splitwiseKind, 'm1'), isNull);
    });

    test('next revision edits in place; a skipped or repeated revision is refused or ignored', () async {
      await repo.applyBill(0, _splitwiseBill());
      final r2 = await repo.applyBill(0, _splitwiseBill(owed: 150000, revision: 2));
      expect((r2 as Saved).ids, isEmpty);
      expect((await stored('new2')).amount, 150000);
      expect((await l.store.sourceEntries('splitwise', 'exp-1'))!.$1.revision, 2);

      final skipped = await repo.applyBill(0, _splitwiseBill(owed: 1, revision: 4));
      expect((skipped as Refused).message, SourcesRepository.changedMessage);
      expect((await stored('new2')).amount, 150000);
      expect((await repo.load()).bill('b1')!.revision, 2);
    });

    test('a broken plan is refused with its rule message and rolls back everything', () async {
      final r = await repo.applyBill(0, _splitwiseBill().copyWith(bankAccountId: null));
      expect(r, isA<Refused>());
      expect(await l.storedTxs(), hasLength(1));
      expect((await repo.load()).bills, isEmpty);
      expect(await l.store.sourceEntries('splitwise', 'exp-1'), isNull);
    });

    test('adopting an existing entry needs the updatedAt the screen read', () async {
      await l.store.atomic(
        0,
        (w) async => w.save(
          SingleEntry(Fx.tx('hdfc', type: TxType.transfer, category: null, account: 'bank', to: 'sw', amount: 300000)),
        ),
      );
      final read = (await stored('hdfc')).updatedAt;
      final stale = await repo.applyBill(
        0,
        _splitwiseBill(),
        adopt: {EntryRole.paidTransfer: 'hdfc'},
        expectedUpdatedAt: {'hdfc': read - 1},
      );
      expect((stale as Refused).message, LedgerStore.changedMessage);
      final ok = await repo.applyBill(
        0,
        _splitwiseBill(),
        adopt: {EntryRole.paidTransfer: 'hdfc'},
        expectedUpdatedAt: {'hdfc': read},
      );
      expect((ok as Saved).ids, ['new1']);
      expect((await l.store.sourceEntries('splitwise', 'exp-1'))!.$1.txIds, containsAll(['hdfc', 'new1']));
    });
  });

  group('generation check', () {
    test('a restore in between refuses both write paths', () async {
      await l.simulateRestore(await l.dao.snapshot());
      final r = await repo.applyBill(0, _splitwiseBill());
      expect((r as Refused).message, LedgerStore.replacedMessage);
      expect(await repo.saveRecords(0, (s) => s.copyWith(counterparties: const [])), SourcesRepository.replacedMessage);
      expect(await repo.applyBill(1, _splitwiseBill()), isA<Saved>());
    });
  });

  group('saveRecords (own rows only)', () {
    test('cannot change bills or roles without entries, and validates the result', () async {
      await repo.applyBill(0, _splitwiseBill());
      expect(
        await repo.saveRecords(0, (s) => s.copyWith(bills: [s.bill('b1')!.copyWith(owed: 1)])),
        SourcesRepository.changedMessage,
      );
      expect(await repo.saveRecords(0, (s) => s.copyWith(counterparties: const [_manualFriend])), isNotNull);
      expect(
        await repo.saveRecords(
          0,
          (s) => s.copyWith(
            cutovers: [Cutover(source: SourceKind.splitwise, date: _day)],
          ),
        ),
        isNull,
      );
      expect((await repo.load()).cutovers, hasLength(1));
    });
  });

  group('SourcesGuards', () {
    setUp(() async => expect(await repo.applyBill(0, _splitwiseBill()), isA<Saved>()));

    test('refuses money, date, account and category changes; note and tags pass', () async {
      final share = await stored('new2');
      for (final changed in [
        share.copyWith(amount: 1),
        share.copyWith(date: share.date - 2 * 86400000),
        share.copyWith(accountId: 'cash'),
        share.copyWith(categoryId: null),
      ]) {
        expect(await l.store.submitEntry(SingleEntry(changed), expectedDatasetGeneration: 0), isA<EntryFailed>());
        expect((await l.store.atomic(0, (w) => w.edit([changed])) as Refused).message, SourcesGuards.message);
      }
      expect(await l.store.submitEntry(InstallmentEntry(share, 3), expectedDatasetGeneration: 0), isA<EntryFailed>());
      expect(
        await l.store.submitEntry(
          SingleEntry(share.copyWith(note: 'Dinner with A', tags: 'trip')),
          expectedDatasetGeneration: 0,
        ),
        isA<EntrySaved>(),
      );
      expect((await stored('new2')).amount, 100000);
    });

    test('refuses trash and purge of bill entries; other entries are untouched by the guard', () async {
      expect((await l.store.atomic(0, (w) => w.trash(['new1'])) as Refused).message, SourcesGuards.deleteMessage);
      expect(await guard.purgeIssue(['new2']), SourcesGuards.deleteMessage);
      expect(await l.store.atomic(0, (w) => w.trash(['t1'])), isA<Saved>());
    });

    test('accounts the bills use keep currency and transfer-as-expense off', () async {
      expect(await guard.accountIssue([_sw.copyWith(transferAsExpense: true)]), SourcesGuards.accountMessage);
      expect(await guard.accountIssue([Fx.bank.copyWith(currency: 'USD')]), SourcesGuards.accountMessage);
      expect(await guard.accountIssue([Fx.cash.copyWith(name: 'Wallet')]), isNull);
    });

    test('owner key is shared-sources and only F5 blocks skip the guard', () async {
      expect(guard.ownerKey, 'shared-sources');
      expect(SourcesRepository.sourceOf(_splitwiseBill()), const EntrySource('splitwise', 'exp-1', 1));
      final changed = (await stored('new2')).copyWith(amount: 1);
      expect(await l.store.atomic(0, (w) => w.edit([changed]), owner: 'shared-sources'), isA<Saved>());
    });

    test('a deleted bill trashes its entries; they come back only through People', () async {
      final gone = await repo.applyBill(0, _splitwiseBill(paid: 0, owed: 0, revision: 2));
      expect(gone, isA<Saved>());
      expect((await repo.load()).rolesOf('b1'), isEmpty);
      final (_, states) = (await l.store.sourceEntries('splitwise', 'exp-1'))!;
      expect(states.map((e) => e.$2).toSet(), {SourceEntryState.inBin});
      expect(await guard.restoreOnlyAsWhole(), {'new1', 'new2'});

      final messages = <String>[];
      final sub = l.store.messages.listen(messages.add);
      await l.store.restoreFromTrash(['new1', 'new2'], expectedDatasetGeneration: 0);
      await l.settle();
      expect(messages, [SourcesGuards.restoreFromPeople]);
      expect((await l.storedTxs()).map((t) => t.id), ['t1']);
      expect((await l.store.atomic(0, (w) => w.restore(['new2'])) as Refused).message, SourcesGuards.restoreFromPeople);
      await sub.cancel();
      // Nothing left to protect: emptying the bin is allowed and the source stays "seen, gone".
      expect(await guard.purgeIssue(['new1', 'new2']), isNull);
      await l.store.deleteForever(['new1', 'new2'], expectedDatasetGeneration: 0);
      expect((await l.store.sourceEntries('splitwise', 'exp-1'))!.$1.txIds, isEmpty);
    });

    test('no F5 records: the guard decodes nothing and allows everything', () async {
      final empty = await TestLedger.open();
      addTearDown(empty.close);
      final g = SourcesGuards(empty.db);
      expect(await g.trashIssue(['t1']), isNull);
      expect(await g.bulkIssue([Fx.tx('t1', amount: 5)]), isNull);
      expect(await g.accountIssue([Fx.cash.copyWith(currency: 'USD')]), isNull);
      expect(await g.restoreOnlyAsWhole(), isEmpty);
    });
  });
}
