// F10 slice A1: every store write runs boundary → one transaction → startup ready → generation → checks.
// Gap reproductions live in ledger_store_gaps_test.dart; these pin the rest of A1.
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/core/database/orbit_database.dart' show EntrySourceRow;
import 'package:orbit/shared/ledger/data/ledger_store.dart';
import 'package:orbit/shared/ledger/domain/entry_write_request.dart';
import 'package:orbit/shared/ledger/domain/models.dart';

import '../../../support/ledger_fixture.dart';

class _RefuseBulk extends LedgerGuards {
  @override
  Future<String?> bulkIssue(List<Tx> updated) async => 'Synthetic guard refused.';
}

void main() {
  late TestLedger l;
  tearDown(() => l.close());

  Future<List<String>> messages(Future<void> Function() action) async {
    final out = <String>[];
    final sub = l.store.messages.listen(out.add);
    await action();
    await l.settle();
    await sub.cancel();
    return out;
  }

  test('a refused write that already wrote rolls back without reloading the store (R1, 12 Nov)', () async {
    l = await TestLedger.open(guards: _ThrowsAfterEmpty());
    await l.store.deleteTxs(['t1']);
    await l.settle();
    var reloads = 0;
    void count() => reloads++;
    l.store.addListener(count);
    final out = await messages(() => expectLater(l.store.emptyTrash(), throwsStateError));
    l.store.removeListener(count);
    expect(reloads, 0);
    expect(out, isEmpty);
    expect(l.store.trash.map((t) => t.id), ['t1']);
  });

  test('a committed write reloads the store once', () async {
    l = await TestLedger.open();
    var reloads = 0;
    void count() => reloads++;
    l.store.addListener(count);
    await l.store.updateTxs([Fx.tx('t1', amount: 250)]);
    await l.settle();
    l.store.removeListener(count);
    expect(reloads, 1);
    expect(l.store.state.txs.single.amount, 250);
  });

  test('bulk and bin calls refuse a stale dataset generation', () async {
    l = await TestLedger.open();
    final stale = l.runtime.datasetGeneration.value;
    l.runtime.datasetGeneration.value++;
    final out = await messages(() async {
      await l.store.updateTxs([Fx.tx('t1', amount: 1)], expectedDatasetGeneration: stale);
      await l.store.deleteTxs(['t1'], expectedDatasetGeneration: stale);
    });
    expect(out, [LedgerStore.replacedMessage, LedgerStore.replacedMessage]);
    expect((await l.storedTxs()).single.amount, 100);
  });

  test('bulk edit of an entry deleted meanwhile changes nothing', () async {
    l = await TestLedger.open(data: Fx.ledger(txs: [Fx.tx('t1'), Fx.tx('t2')]));
    l.writeBehindStore("DELETE FROM txs WHERE id = 't2'");
    final out = await messages(() => l.store.updateTxs([Fx.tx('t1', amount: 5), Fx.tx('t2', amount: 5)]));
    expect(out.single, contains('deleted meanwhile'));
    expect((await l.storedTxs()).single.amount, 100);
  });

  test('a guard refusal on bulk edit reaches messages and writes nothing', () async {
    l = await TestLedger.open(guards: _RefuseBulk());
    final out = await messages(() => l.store.updateTxs([Fx.tx('t1', amount: 5)]));
    expect(out, ['Synthetic guard refused.']);
    expect((await l.storedTxs()).single.amount, 100);
  });

  test('bulk edit cannot attach a missing tag but keeps historical missing tags', () async {
    l = await TestLedger.open(
      data: Fx.ledger(txs: [Fx.tx('t1', tags: 'old')]),
    );
    final out = await messages(() => l.store.updateTxs([Fx.tx('t1', tags: 'gone')]));
    expect(out.single, contains('tag is no longer available'));
    expect((await l.storedTxs()).single.tags, 'old');
    await l.store.updateTxs([Fx.tx('t1', tags: 'old', amount: 7)]);
    expect((await l.storedTxs()).single.amount, 7);
  });

  test('balance adjustment cannot create entries on an unavailable account', () async {
    l = await TestLedger.open();
    final out = await messages(() => l.store.setBalance('missing', 0, 10));
    expect(out.single, contains('account or category'));
    expect((await l.storedTxs()).map((t) => t.id), ['t1']);
  });

  test('updatedAt strictly increases on edit, even within one millisecond', () async {
    l = await TestLedger.open(
      data: Fx.ledger(txs: [Fx.tx('t1', updatedAt: Fx.now + 5)]),
    );
    await l.store.updateTxs([Fx.tx('t1', amount: 7)]);
    expect((await l.storedTxs()).single.updatedAt, Fx.now + 6);
    await l.store.submitEntry(SingleEntry(Fx.tx('t1', amount: 8, updatedAt: Fx.now)), expectedDatasetGeneration: 0);
    expect((await l.storedTxs()).single.updatedAt, Fx.now + 7);
  });

  test('Undo of a bulk edit is refused when an entry changed after it', () async {
    l = await TestLedger.open();
    await l.store.updateTxs([Fx.tx('t1', amount: 999)]);
    await l.settle();
    final undo = l.store.undo.value!;
    await l.store.updateTxs([Fx.tx('t1', amount: 444)]);
    final out = await messages(() async => l.store.runUndo(undo));
    expect(out.single, contains('changed since'));
    expect((await l.storedTxs()).single.amount, 444);
  });

  test('Undo of a bulk edit writes the stored rows back with a newer stamp', () async {
    l = await TestLedger.open();
    await l.store.updateTxs([Fx.tx('t1', amount: 999)]);
    await l.settle();
    final stamp = (await l.storedTxs()).single.updatedAt;
    l.store.runUndo(l.store.undo.value!);
    await l.settle();
    final t = (await l.storedTxs()).single;
    expect(t.amount, 100);
    expect(t.updatedAt, greaterThan(stamp));
  });

  test('Undo of a delete puts the entries back', () async {
    l = await TestLedger.open();
    await l.store.deleteTxs(['t1']);
    await l.settle();
    l.store.runUndo(l.store.undo.value!);
    await l.settle();
    expect((await l.storedTxs()).map((t) => t.id), ['t1']);
    expect(l.store.trash, isEmpty);
  });

  test('repair excludes feature-owned entries and undo returns a marked entry to the list', () async {
    final eligible = Fx.tx('missing', category: null).copyWith(note: 'Difference');
    final linked = eligible.copyWith(id: 'linked');
    l = await TestLedger.open(data: Fx.ledger(txs: [eligible, linked]));
    await l.db
        .into(l.db.entrySources)
        .insert(
          const EntrySourceRow(
            kind: 'capture',
            externalId: 'synthetic',
            revision: 1,
            txIds: '["linked"]',
            updatedAt: 1,
          ),
        );
    await l.settle();
    expect(l.store.state.uncategorisedEntries.map((row) => row.id), [eligible.id]);
    final generation = l.runtime.datasetGeneration.value;
    await l.store.markBalanceAdjustment(linked, opening: true, expectedDatasetGeneration: generation);
    expect((await l.dao.txsByIds([linked.id])).single.categoryId, isNull);
    await l.store.markBalanceAdjustment(eligible, opening: true, expectedDatasetGeneration: generation);
    expect((await l.dao.txsByIds([eligible.id])).single.categoryId, SystemCategories.openingExpense);
    expect(l.store.state.uncategorisedEntries, isEmpty);
    expect(l.store.state.balances['cash'], -200);
    l.store.runUndo(l.store.undo.value!);
    await l.settle();
    expect(l.store.state.uncategorisedEntries.map((row) => row.id), [eligible.id]);
    expect(l.store.state.balances['cash'], -200);
  });

  test('adding an account with an opening balance writes account and entry together', () async {
    l = await TestLedger.open();
    const wallet = Account(id: 'w', name: 'Wallet', groupId: 'g', currency: 'INR', hidden: false, sortOrder: 2);
    await l.store.addAccount(wallet, 5000);
    await l.settle();
    expect(l.store.state.balances['w'], 5000);
  });

  test('a category deleted with no use is removed; a used one is archived', () async {
    const parent = Category(id: 'p', name: 'P', type: TxType.expense, parentId: null, sortOrder: 1, archived: false);
    const child = Category(id: 'c', name: 'C', type: TxType.expense, parentId: 'p', sortOrder: 2, archived: false);
    l = await TestLedger.open(data: Fx.ledger(categories: const [Fx.food, parent, child]));
    await l.store.deleteCategory(child);
    await l.store.deleteCategory(parent);
    await l.settle();
    expect(l.store.state.categories.map((c) => c.id), ['food']);
    await l.store.deleteCategory(Fx.food);
    await l.settle();
    expect(l.store.state.categories.firstWhere((c) => c.id == 'food').archived, isTrue);
  });
}

class _ThrowsAfterEmpty extends LedgerGuards {
  @override
  Future<void> afterEmptyTrash() async => throw StateError('synthetic');
}
