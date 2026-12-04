import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/shared/ledger/data/entry_sources_module.dart';
import 'package:orbit/shared/ledger/data/ledger_store.dart';
import 'package:orbit/shared/ledger/domain/entry_sources.dart';
import 'package:orbit/shared/ledger/domain/entry_write_request.dart';
import 'package:orbit/shared/ledger/domain/models.dart';

import '../../../support/ledger_fixture.dart';

class _Owner extends LedgerGuards {
  _Owner(this.ownerKey);
  @override
  final String ownerKey;
  @override
  Future<String?> entryIssue(EntryWriteRequest r) async => 'Blocked by $ownerKey';
  @override
  Future<String?> trashIssue(List<String> ids) async => 'Blocked by $ownerKey';
}

void main() {
  late TestLedger l;
  setUp(() async => l = await TestLedger.open());
  tearDown(() => l.close());
  const source = EntrySource('capture', 'synthetic', 1);

  test('check rolls back entries and own rows without revision, reload or message', () async {
    var reloads = 0;
    l.store.addListener(() => reloads++);
    final messages = <String>[];
    final sub = l.store.messages.listen(messages.add);
    final revision = l.runtime.boundary.revision;
    final r = await l.store.check(0, (w) async {
      await w.save(SingleEntry(Fx.tx('preview')));
      await w.db.customStatement("UPDATE accounts SET name = 'preview name' WHERE id = 'cash'");
    }, source: source);
    expect(r, isA<Saved>());
    expect((await l.dao.allAccounts()).firstWhere((a) => a.id == 'cash').name, 'Cash');
    await l.settle();
    expect(await l.store.sourceEntries('capture', 'synthetic'), isNull);
    expect((await l.storedTxs()).map((t) => t.id), ['t1']);
    expect(l.runtime.boundary.revision, revision);
    expect(reloads, 0);
    expect(messages, isEmpty);
    await sub.cancel();
  });

  test('successful check forecasts ids and always rolls back', () async {
    final r = await l.store.check(0, (w) async => w.save(SingleEntry(Fx.tx('preview'))), source: source);
    expect((r as Saved).ids, ['preview']);
    expect(await l.store.sourceEntries(source.kind, source.externalId), isNull);
    expect((await l.storedTxs()).map((t) => t.id), ['t1']);
  });

  test('caught refusal still rolls back earlier writes and returns no toast', () async {
    final r = await l.store.atomic(0, (w) async {
      await w.save(SingleEntry(Fx.tx('new')));
      try {
        w.refuse('Synthetic refusal');
      } catch (_) {}
    }, source: source);
    expect((r as Refused).message, 'Synthetic refusal');
    expect((await l.storedTxs()).map((t) => t.id), ['t1']);
    expect(await l.store.sourceEntries(source.kind, source.externalId), isNull);
  });

  test('source retries skip block; revisions link, unlink and forget', () async {
    expect(await l.store.atomic(0, (w) async => w.save(SingleEntry(Fx.tx('new'))), source: source), isA<Saved>());
    expect(await l.store.atomic(0, (_) async => fail('retry ran'), source: source), isA<AlreadySaved>());
    await l.store.atomic(0, (w) async {
      expect(w.existing!.txIds, ['new']);
      await w.link(['t1']);
      await w.unlink(['new']);
    }, source: const EntrySource('capture', 'synthetic', 2));
    expect((await l.store.entrySources('t1')).single.revision, 2);
    expect(await l.store.entrySources('new'), isEmpty);
    await l.store.atomic(0, (w) => w.forget(), source: const EntrySource('capture', 'synthetic', 3));
    expect(await l.store.sourceEntries(source.kind, source.externalId), isNull);
  });

  test('links survive bin and restore; purge keeps seen-empty record', () async {
    await l.store.atomic(0, (w) => w.link(['t1']), source: source);
    await l.store.atomic(0, (w) => w.trash(['t1']));
    expect((await l.store.sourceEntries(source.kind, source.externalId))!.$2.single.$2, SourceEntryState.inBin);
    await l.store.atomic(0, (w) => w.restore(['t1']));
    expect((await l.store.sourceEntries(source.kind, source.externalId))!.$2.single.$2, SourceEntryState.active);
    await l.store.atomic(0, (w) => w.trash(['t1']));
    await l.store.deleteForever(['t1']);
    expect((await l.store.sourceEntries(source.kind, source.externalId))!.$1.txIds, isEmpty);
    expect(await l.store.atomic(0, (_) async => fail('purged retry ran'), source: source), isA<AlreadySaved>());
  });

  test('owner block skips only its own guard', () async {
    l.store.guards = CompositeGuards([_Owner('trading'), _Owner('goal-links')]);
    final r = await l.store.atomic(0, (w) async => w.save(SingleEntry(Fx.tx('new'))), owner: 'trading');
    expect((r as Refused).message, 'Blocked by goal-links');
    l.store.guards = _Owner('trading');
    expect(await l.store.atomic(0, (w) async => w.save(SingleEntry(Fx.tx('new'))), owner: 'trading'), isA<Saved>());
  });

  test('remove needs owner and cannot resurrect a link finalized in the same block', () async {
    expect(await l.store.atomic(0, (w) => w.remove(['t1'])), isA<Failed>());
    l.store.guards = _Owner('trading');
    await l.store.atomic(
      0,
      (w) async {
        await w.link(['t1']);
        await w.remove(['t1']);
      },
      owner: 'trading',
      source: source,
    );
    expect((await l.store.sourceEntries(source.kind, source.externalId))!.$1.txIds, isEmpty);
    expect(await l.storedTxs(), isEmpty);
  });

  test('stale generation and stale updatedAt refuse before changes', () async {
    expect(await l.store.atomic(99, (_) async => fail('stale block ran')), isA<Refused>());
    final r = await l.store.atomic(0, (w) => w.edit([Fx.tx('t1', amount: 2)], expectedUpdatedAt: {'t1': 0}));
    expect((r as Refused).message, LedgerStore.changedMessage);
    expect((await l.storedTxs()).single.amount, 100);
  });

  test('fee and instalment entries are all linked to their source', () async {
    final transfer = await l.store.atomic(0, (w) async {
      await w.save(TransferEntry(Fx.tx('transfer', type: TxType.transfer, category: null, to: 'bank'), 5));
    }, source: source) as Saved;
    expect(transfer.ids.first, 'transfer');
    expect(transfer.ids, hasLength(2));
    expect((await l.store.sourceEntries(source.kind, source.externalId))!.$1.txIds, transfer.ids);
    final parts = await l.store.atomic(0, (w) async {
      await w.save(InstallmentEntry(Fx.tx('parts', amount: 90), 3));
    }, source: const EntrySource('capture', 'parts', 1)) as Saved;
    expect(parts.ids, hasLength(3));
    expect((await l.store.sourceEntries('capture', 'parts'))!.$1.txIds, parts.ids);
  });

  test('budget and feature rows roll back together after an exception', () async {
    final r = await l.store.atomic(0, (w) async {
      await w.saveBudget(const Budget(id: 'budget', categoryId: null, amount: 20, sortOrder: 0));
      await w.db.customStatement("UPDATE accounts SET name = 'changed' WHERE id = 'cash'");
      throw StateError('synthetic');
    });
    expect(r, isA<Failed>());
    expect((await l.dao.snapshot()).budgets, isEmpty);
    expect((await l.dao.allAccounts()).firstWhere((a) => a.id == 'cash').name, 'Cash');
  });

  test('a caught writer exception still refuses the whole block', () async {
    final r = await l.store.atomic(0, (w) async {
      await w.save(SingleEntry(Fx.tx('new')));
      try {
        await w.remove(['t1']);
      } catch (_) {}
    });
    expect(r, isA<Failed>());
    expect((await l.storedTxs()).map((t) => t.id), ['t1']);
  });

  test('saved writer cannot write after its transaction has finished', () async {
    late LedgerWriter writer;
    await l.store.atomic(0, (w) async {
      writer = w;
    });
    await expectLater(writer.trash(['t1']), throwsStateError);
    expect((await l.storedTxs()).map((t) => t.id), ['t1']);
  });

  test('two sources can link one entry and refunds retain their sign', () async {
    await l.store.atomic(0, (w) async {
      await w.save(SingleEntry(Fx.tx('refund', amount: -10)));
    }, source: source);
    await l.store.atomic(0, (w) => w.link(['refund']), source: const EntrySource('splitwise', 'bill', 1));
    expect((await l.store.entrySources('refund')).length, 2);
    expect((await l.storedTxs()).firstWhere((t) => t.id == 'refund').amount, -10);
  });

  test('source module round trip prunes missing ids, old backups clear, malformed blocks', () async {
    await l.store.atomic(0, (w) => w.link(['t1']), source: source);
    final module = EntrySourcesModule(l.db);
    final rows = (await module.backupRows())[module.name]!;
    rows.single['txIds'] = ['t1', 'gone'];
    final snapshot = EntrySourcesModule.fromBackup(rows);
    await module.replace(snapshot.rows);
    expect((await l.store.sourceEntries(source.kind, source.externalId))!.$1.txIds, ['t1']);
    expect(
      EntrySourcesModule.fromBackup([
        {'kind': 1},
      ]).findings,
      isNotEmpty,
    );
    await expectLater(module.replace({'bad': '{}'}), throwsFormatException);
    expect((await module.capture()).rows, isNotEmpty);
    await module.replace({});
    expect((await module.capture()).rows, isEmpty);
  });
}
