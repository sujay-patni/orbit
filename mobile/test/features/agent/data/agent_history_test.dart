import 'dart:convert';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/core/database/orbit_database.dart';
import 'package:orbit/features/agent/data/agent_history.dart';
import 'package:orbit/features/backup/data/backup.dart';
import 'package:orbit/features/backup/data/portable_modules.dart';
import 'package:orbit/shared/ledger/domain/models.dart' show OrbitData;

AgentChange change(String id, int at, {String? undoOf, int? undoneAt}) => AgentChange(
  id: id,
  connectionId: 'c1',
  connectionName: 'Claude Code on Mac',
  tool: 'orbit_commit',
  requestKey: 'k-$id',
  summary: 'Added expense ₹450, Food → Lunch',
  entryIds: ['tx-$id'],
  before: null,
  after: {'amount': 45000, 'note': 'quote " and \\ slash'},
  createdAt: at,
  undoneAt: undoneAt,
  undoOf: undoOf,
);

void main() {
  late OrbitDatabase db;
  late AgentHistoryStore store;
  setUp(() {
    db = OrbitDatabase(NativeDatabase.memory());
    store = AgentHistoryStore(db);
  });
  tearDown(() => db.close());

  test('insert, read back, newest first with keyset paging', () async {
    for (var i = 0; i < 5; i++) {
      await store.insert(change('h$i', 1000 + (i ~/ 2)));
    }
    final first = await store.page(limit: 2);
    expect(first.map((c) => c.id), ['h4', 'h3']);
    final next = await store.page(limit: 2, beforeCreatedAt: first.last.createdAt, beforeId: first.last.id);
    expect(next.map((c) => c.id), ['h2', 'h1']);
    expect(await store.byId('h0'), change('h0', 1000));
  });

  test('mark undone once', () async {
    await store.insert(change('h', 10));
    await expectLater(store.markUndone('h', 5), throwsFormatException);
    expect((await store.byId('h'))!.undone, isFalse);
    expect(await store.markUndone('h', 20), isTrue);
    expect(await store.markUndone('h', 30), isFalse);
    expect(await store.markUndone('missing', 30), isFalse);
    expect((await store.byId('h'))!.undoneAt, 20);
  });

  test('invalid rows are refused', () async {
    expect(() => store.insert(change('h', -1)), throwsFormatException);
    expect(() => store.insert(change('h', 10, undoOf: 'h')), throwsFormatException);
    expect(() => store.insert(change('h', 10, undoneAt: 5)), throwsFormatException);
  });

  test('module is registered after the 0.4.2 modules and is in every backup', () {
    final order = PortableModules.restoreOrder;
    for (final m in const ['savedSearches', 'goals', 'categorisationRules', 'sharedExpenses', 'investments']) {
      expect(order.indexOf(AgentHistoryModule.moduleName), greaterThan(order.indexOf(m)), reason: m);
    }
    expect(Backup.moduleNames, contains(AgentHistoryModule.moduleName));
  });

  test('backup rows round trip through fromBackup and replace', () async {
    await store.insert(change('a', 10, undoneAt: 20));
    await store.insert(change('b', 20, undoOf: 'a'));
    final module = AgentHistoryModule(db);
    final rows = (await module.backupRows())[AgentHistoryModule.moduleName]!;
    final decoded = [for (final r in rows) jsonDecode(jsonEncode(r)) as Map<String, dynamic>];
    final snapshot = AgentHistoryModule.fromBackup(decoded);
    expect(snapshot.findings, isEmpty);
    expect(
      AgentHistoryModule.staticFindings(
        snapshot,
        const OrbitData(groups: [], accounts: [], categories: [], txs: [], recurring: [], currencies: []),
      ),
      isEmpty,
    );
    await db.delete(db.agentHistory).go();
    await module.replace(snapshot.rows);
    expect((await module.capture()).rows, snapshot.rows);
    expect(await store.page(), [change('b', 20, undoOf: 'a'), change('a', 10, undoneAt: 20)]);
  });

  test('history and its caller transaction roll back together', () async {
    await store.insert(change('existing', 10));
    await expectLater(
      db.transaction(() async {
        await store.insert(change('new', 20));
        await store.markUndone('existing', 30);
        throw StateError('synthetic save failure');
      }),
      throwsStateError,
    );
    expect(await store.byId('new'), isNull);
    expect((await store.byId('existing'))!.undoneAt, isNull);
  });

  test('backup refuses orphaned undo history', () async {
    await store.insert(change('orphan', 20, undoOf: 'missing'));
    final module = AgentHistoryModule(db);
    await expectLater(module.capture(), throwsFormatException);
    await expectLater(module.backupRows(), throwsFormatException);
  });

  test('invalid replacement leaves existing history intact', () async {
    await store.insert(change('existing', 10));
    final module = AgentHistoryModule(db);
    final original = (await module.capture()).rows;
    await expectLater(module.replace({'invalid': '{}'}), throwsFormatException);
    expect((await module.capture()).rows, original);
  });

  test('damaged backup sections are blocking findings, never dropped', () {
    final good = AgentHistoryCodec.toJson(change('a', 10));
    for (final bad in <List<Map<String, dynamic>>>[
      [
        {...good, 'extra': 1},
      ],
      [
        {...good}..remove('summary'),
      ],
      [
        {...good, 'createdAt': '10'},
      ],
      [
        {
          ...good,
          'entryIds': [1],
        },
      ],
      [
        {
          ...good,
          'entryIds': [' '],
        },
      ],
      [
        {
          ...good,
          'entryIds': ['a', 'a'],
        },
      ],
      [
        {...good, 'undoOf': ' '},
      ],
      [
        {...good, 'undoOf': 'missing'},
      ],
      [good, good],
    ]) {
      final s = AgentHistoryModule.fromBackup(bad);
      expect(s.rows, isEmpty);
      expect(s.findings.single.code, 'agent_history_invalid');
    }
  });
}
