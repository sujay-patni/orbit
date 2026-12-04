// F10 slice A design probes: pin the Drift and boundary behaviour that `store.atomic` and `store.check`
// rely on (CHECKPOINT "Not verified"). These assert what the 0.4.2 code does today and must stay green.
import 'package:flutter_test/flutter_test.dart';

import '../../../support/ledger_fixture.dart';

void main() {
  late TestLedger l;
  setUp(() async => l = await TestLedger.open());
  tearDown(() => l.close());

  test('an outer transaction that throws undoes writes made by DAO helpers with their own transaction', () async {
    await expectLater(
      l.runtime.boundary.mutate(
        () => l.db.transaction(() async {
          await l.dao.upsertTx(Fx.tx('x'));
          await l.dao.moveToTrash([
            't1',
          ], Fx.now); // opens its own (nested) transaction
          throw StateError('refused');
        }),
      ),
      throwsStateError,
    );
    final snap = await l.dao.snapshot();
    expect(snap.txs.map((t) => t.id), ['t1']);
    expect(await l.dao.ledgerRows().then((r) => r.trash), isEmpty);
  });

  // Found 12 Nov: Drift still reports the table as changed after a rollback, so every refused `atomic` and
  // every `store.check` dry run causes one extra (harmless) store reload. Slice A accepts that; if it shows in
  // measurements, the dry run can skip the write step instead.
  test('a rolled-back transaction still notifies listeners once (one extra reload)', () async {
    var events = 0;
    final sub = l.dao.changes().listen((_) => events++);
    await l.settle();
    events = 0;
    try {
      await l.db.transaction(() async {
        await l.dao.upsertTx(Fx.tx('x'));
        throw StateError('refused');
      });
    } catch (_) {}
    await l.settle();
    await sub.cancel();
    expect(events, 1);
    expect((await l.storedTxs()).map((t) => t.id), [
      't1',
    ], reason: 'the write itself is undone');
  });

  test('boundary.mutate counts a revision even when nothing was written (so a dry run belongs in read)', () async {
    final before = l.runtime.boundary.revision;
    await l.runtime.boundary.mutate(() async {});
    expect(l.runtime.boundary.revision, before + 1);
    await l.runtime.boundary.read(() async {});
    expect(l.runtime.boundary.revision, before + 1);
  });

  test('a write inside boundary.read is possible, so the dry run must roll back itself', () async {
    await l.runtime.boundary.read(() async {
      try {
        await l.db.transaction(() async {
          await l.dao.upsertTx(Fx.tx('x'));
          throw const _Rollback();
        });
      } on _Rollback {
        // expected
      }
    });
    expect((await l.storedTxs()).map((t) => t.id), ['t1']);
  });
}

class _Rollback implements Exception {
  const _Rollback();
}
