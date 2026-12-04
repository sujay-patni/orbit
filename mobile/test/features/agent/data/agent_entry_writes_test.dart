import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/app/orbit_runtime.dart';
import 'package:orbit/features/agent/data/agent_connections.dart';
import 'package:orbit/features/agent/data/agent_entry_writes.dart';
import 'package:orbit/features/agent/data/agent_history.dart';
import 'package:orbit/features/agent/domain/mcp/agent_caller.dart';
import 'package:orbit/shared/ledger/data/ledger_store.dart';

import '../../../support/ledger_fixture.dart';

void main() {
  late TestLedger ledger;
  late AgentConnectionStore connections;
  late AgentEntryWrites writes;
  late AgentConnection writer;
  late int now;
  var ids = 0;

  setUp(() async {
    ledger = await TestLedger.open();
    now = Fx.now;
    connections = AgentConnectionStore(
      ledger.db,
      ledger.runtime.boundary,
      ledger.runtime.datasetGeneration,
      isReady: () => ledger.runtime.startup.value is StartupReady,
      clock: () => now,
    );
    writes = AgentEntryWrites(ledger.store, connections, clock: () => now, newId: () => 'id-${ids++}');
    writer = (await connections.create(
      name: 'Synthetic writer',
      scopes: {AgentScope.read, AgentScope.write},
      hiddenAccountIds: {'bank'},
      expectedGeneration: 0,
    )).connection;
  });
  tearDown(() => ledger.close());

  const lunch = {
    'type': 'expense',
    'account_id': 'cash',
    'amount': 45000,
    'date': '2026-11-04',
    'category_id': 'food',
    'note': 'Synthetic lunch',
  };
  Future<int> entryCount() async => (await ledger.dao.snapshot()).txs.length;
  Future<List<AgentChange>> history() => AgentHistoryStore(ledger.db).page();

  test('preview saves nothing; commit saves the entry, its history row and the source once', () async {
    final before = await entryCount();
    final p = await writes.preview(writer, lunch, expectedGeneration: 0);
    expect(await entryCount(), before);
    expect(await history(), isEmpty);
    expect(p['summary'], contains('expense'));
    expect(p['summary'], contains('Cash'));

    final c = await writes.commit(writer, previewId: p['previewId']! as String, requestKey: 'k-1');
    expect(c['status'], 'saved');
    final saved = (c['entryIds']! as List).cast<String>();
    expect(saved, hasLength(1));
    expect(await entryCount(), before + 1);
    final tx = (await ledger.dao.txsByIds(saved)).single;
    expect(
      (tx.type, tx.accountId, tx.amount, tx.categoryId, tx.note),
      ('expense', 'cash', 45000, 'food', 'Synthetic lunch'),
    );
    final h = (await history()).single;
    expect(
      (h.connectionId, h.connectionName, h.tool, h.requestKey, h.entryIds.join(',')),
      (writer.id, 'Synthetic writer', 'orbit_add_entry', 'k-1', saved.join(',')),
    );
    final source = await ledger.store.sourceEntries('agent', '${writer.id}:k-1');
    expect(source!.$1.txIds, saved);

    // A retry with the same request key (new preview, same key) writes nothing.
    final again = await writes.preview(writer, lunch, expectedGeneration: 0);
    final retry = await writes.commit(writer, previewId: again['previewId']! as String, requestKey: 'k-1');
    expect(retry['status'], 'already_saved');
    expect(retry['entryIds'], saved);
    expect(await entryCount(), before + 1);
    expect(await history(), hasLength(1));
  });

  test('a read-only connection cannot preview or commit', () async {
    final reader = (await connections.create(name: 'Reader', expectedGeneration: 0)).connection;
    await expectLater(writes.preview(reader, lunch, expectedGeneration: 0), throwsA(isA<AgentRefusal>()));
    final p = await writes.preview(writer, lunch, expectedGeneration: 0);
    await expectLater(
      writes.commit(reader, previewId: p['previewId']! as String, requestKey: 'k'),
      throwsA(isA<AgentRefusal>()),
    );
  });

  test('hidden, unknown and invalid input is refused before anything is saved', () async {
    final before = await entryCount();
    for (final bad in <Map<String, Object?>>[
      {...lunch, 'account_id': 'bank'},
      {...lunch, 'account_id': 'missing'},
      {...lunch, 'type': 'transfer'},
      {...lunch, 'amount': 0},
      {...lunch, 'amount': 4.5},
      {...lunch, 'date': '04/11/2026'},
      {...lunch, 'note': 'x' * 501},
      {...lunch, 'extra': 1},
      {...lunch, 'category_id': 'missing'},
    ]) {
      await expectLater(
        writes.preview(writer, bad, expectedGeneration: 0),
        throwsA(isA<AgentRefusal>()),
        reason: '$bad',
      );
    }
    expect(await entryCount(), before);
  });

  test('an income or expense without a category is refused at preview with the ledger message', () async {
    final before = await entryCount();
    await expectLater(
      writes.preview(writer, {...lunch}..remove('category_id'), expectedGeneration: 0),
      throwsA(predicate((e) => e is AgentRefusal && e.message == 'Choose a category before saving.')),
    );
    expect(await entryCount(), before);
  });

  test('revoked between preview and commit: refused, nothing saved', () async {
    final before = await entryCount();
    final p = await writes.preview(writer, lunch, expectedGeneration: 0);
    await connections.revoke(writer.id, expectedGeneration: 0);
    await expectLater(
      writes.commit(writer, previewId: p['previewId']! as String, requestKey: 'k'),
      throwsA(isA<AgentRefusal>()),
    );
    expect(await entryCount(), before);
    expect(await history(), isEmpty);
  });

  test('previews expire, belong to one connection and die with the dataset generation', () async {
    final other = (await connections.create(
      name: 'Other writer',
      scopes: {AgentScope.read, AgentScope.write},
      expectedGeneration: 0,
    )).connection;
    final p1 = await writes.preview(writer, lunch, expectedGeneration: 0);
    await expectLater(
      writes.commit(other, previewId: p1['previewId']! as String, requestKey: 'k'),
      throwsA(isA<AgentRefusal>()),
    );
    now += AgentEntryWrites.previewLifetime.inMilliseconds;
    await expectLater(
      writes.commit(writer, previewId: p1['previewId']! as String, requestKey: 'k'),
      throwsA(isA<AgentRefusal>()),
    );
    now -= AgentEntryWrites.previewLifetime.inMilliseconds;
    final p2 = await writes.preview(writer, lunch, expectedGeneration: 0);
    ledger.runtime.datasetGeneration.value++;
    await expectLater(
      writes.commit(writer, previewId: p2['previewId']! as String, requestKey: 'k'),
      throwsA(isA<AgentRefusal>()),
    );
    expect(await history(), isEmpty);
  });

  test('a refused save leaves no history row', () async {
    final p = await writes.preview(writer, lunch, expectedGeneration: 0);
    // The category disappears after the preview: the store refuses at commit and rolls back the history row.
    await ledger.db.customStatement("DELETE FROM categories WHERE id = 'food'");
    final result = writes.commit(writer, previewId: p['previewId']! as String, requestKey: 'k');
    await expectLater(result, throwsA(isA<AgentRefusal>()));
    expect(await history(), isEmpty);
    expect(await ledger.store.sourceEntries('agent', '${writer.id}:k'), isNull);
  });
}
