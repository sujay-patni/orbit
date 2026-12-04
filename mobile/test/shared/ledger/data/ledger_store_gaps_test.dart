// F10 slice A, prepared before START (PLAN rev 4, "A1. Same checks everywhere").
// Each test states the behaviour slice A gives; all failed against the 0.4.2 store (TESTS.md, 12 Nov).
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/app/orbit_runtime.dart';
import 'package:orbit/shared/ledger/data/ledger_store.dart';
import 'package:orbit/shared/ledger/domain/entry_write_request.dart';
import 'package:orbit/shared/ledger/domain/models.dart';

import '../../../support/ledger_fixture.dart';

class _ThrowsAfterPurge extends LedgerGuards {
  @override
  Future<void> afterPurge(List<String> ids) async => throw StateError('synthetic failure after purge');
  @override
  Future<void> afterEmptyTrash() async => throw StateError('synthetic failure after empty trash');
}

void main() {
  late TestLedger l;
  tearDown(() => l.close());

  Future<int> stored(String id) async => (await l.storedTxs()).firstWhere((t) => t.id == id).amount;

  test('gap 1: Undo made before a restore does not write old rows into the restored data', () async {
    l = await TestLedger.open();
    await l.store.updateTxs([Fx.tx('t1', amount: 999)]);
    await l.settle();
    final undo = l.store.undo.value!;
    await l.simulateRestore(Fx.ledger(txs: [Fx.tx('t1', amount: 500)]));
    l.store.runUndo(undo);
    await l.settle();
    expect(await stored('t1'), 500, reason: 'restored value must survive a stale Undo');
  });

  test('gap 2a: delete for ever and its feature follow-up are one transaction', () async {
    l = await TestLedger.open(guards: _ThrowsAfterPurge());
    await l.store.deleteTxs(['t1']);
    await l.settle();
    try {
      await l.store.deleteForever(['t1']);
    } catch (_) {}
    await l.settle();
    expect(l.store.trash.map((t) => t.id), ['t1'], reason: 'a failed follow-up must leave the bin as it was');
  });

  test('gap 2b: empty bin and its feature follow-up are one transaction', () async {
    l = await TestLedger.open(guards: _ThrowsAfterPurge());
    await l.store.deleteTxs(['t1']);
    await l.settle();
    try {
      await l.store.emptyTrash();
    } catch (_) {}
    await l.settle();
    expect(l.store.trash.map((t) => t.id), ['t1']);
  });

  test('gap 2c: an entry is not saved while startup recovery is still running', () async {
    l = await TestLedger.open();
    l.runtime.startup.value = const StartupRecovering();
    final r = await l.store.submitEntry(SingleEntry(Fx.tx('x')), expectedDatasetGeneration: 0);
    expect(r, isA<EntryFailed>());
    expect((await l.storedTxs()).map((t) => t.id), isNot(contains('x')));
  });

  test('gap 2d: a bulk edit cannot move entries to a deleted account', () async {
    l = await TestLedger.open();
    await l.store.saveAccount(Fx.bank.copyWith(deleted: true));
    await l.store.updateTxs([Fx.tx('t1', account: 'bank')]);
    await l.settle();
    expect((await l.storedTxs()).single.accountId, 'cash');
  });

  test('gap 3: bulk-edit Undo restores what was in the database, not what the screen last showed', () async {
    l = await TestLedger.open();
    l.writeBehindStore("UPDATE txs SET amount = 300 WHERE id = 't1'");
    expect(l.store.state.txs.single.amount, 100, reason: 'setup: the store must not have seen the change');
    await l.store.updateTxs([Fx.tx('t1', amount: 999)]);
    await l.settle();
    l.store.runUndo(l.store.undo.value!);
    await l.settle();
    expect(await stored('t1'), 300);
  });

  test('gap 4: a category used by an entry the screen has not seen yet is archived, not deleted', () async {
    l = await TestLedger.open();
    const spare = Category(
      id: 'spare',
      name: 'Spare',
      type: TxType.expense,
      parentId: null,
      sortOrder: 1,
      archived: false,
    );
    await l.store.saveCategory(spare);
    await l.settle();
    l.writeBehindStore(
      'INSERT INTO txs (id, type, date, accountId, amount, categoryId, note, description, createdAt, '
      "updatedAt, tags) VALUES ('late', 'expense', ${Fx.now}, 'cash', 50, 'spare', '', '', 1, 1, '')",
    );
    await l.store.deleteCategory(spare);
    await l.settle();
    expect(l.store.state.categories.where((c) => c.id == 'spare').map((c) => c.archived), [true]);
  });

  test('gap 5: setting a balance reaches the target even if the screen passed a stale current balance', () async {
    l = await TestLedger.open();
    expect(l.store.state.balances['cash'], -100, reason: 'setup');
    await l.store.setBalance('cash', 0, 1000); // stale "current": the real balance is -100
    await l.settle();
    expect(l.store.state.balances['cash'], 1000);
  });

  test('gap 6: saving an edit of an entry that was moved to the bin meanwhile is refused', () async {
    l = await TestLedger.open();
    await l.store.deleteTxs(['t1']);
    await l.settle();
    final r = await l.store.submitEntry(SingleEntry(Fx.tx('t1', amount: 200)), expectedDatasetGeneration: 0);
    expect(r, isA<EntryFailed>());
    expect((await l.storedTxs()).map((t) => t.id), isNot(contains('t1')));
    expect(l.store.trash.map((t) => t.id), ['t1']);
  });
}
