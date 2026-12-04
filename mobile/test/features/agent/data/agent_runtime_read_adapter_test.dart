import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/app/orbit_runtime.dart';
import 'package:orbit/features/agent/data/agent_connections.dart';
import 'package:orbit/features/agent/data/agent_runtime_read_adapter.dart';
import 'package:orbit/features/agent/domain/mcp/agent_caller.dart';
import 'package:orbit/features/backup/data/restore_coordinator.dart';

import '../../../support/ledger_fixture.dart';

/// Deterministic fences around the real canonical auth and read paths, not fake auth/snapshots.
class FencedConnections extends AgentConnectionStore {
  FencedConnections(OrbitRuntime r)
    : super(r.db, r.boundary, r.datasetGeneration, isReady: () => r.startup.value is StartupReady);
  Completer<void>? authDone, resumeAuth, readDone, resumeRead;
  int readCallbacks = 0;

  @override
  Future<AgentConnection?> authenticate(
    String? key, {
    bool accessEnabled = false,
    required int expectedGeneration,
  }) async {
    final result = await super.authenticate(key, accessEnabled: accessEnabled, expectedGeneration: expectedGeneration);
    authDone?.complete();
    if (resumeAuth != null) await resumeAuth!.future;
    return result;
  }

  @override
  Future<T> readAuthenticated<T>(
    String key, {
    required AgentConnection expectedConnection,
    required int expectedGeneration,
    required bool Function() accessAllowed,
    required Future<T> Function(AgentConnection current) read,
  }) => super.readAuthenticated(
    key,
    expectedConnection: expectedConnection,
    expectedGeneration: expectedGeneration,
    accessAllowed: accessAllowed,
    read: (current) async {
      readCallbacks++;
      final result = await read(current);
      readDone?.complete();
      if (resumeRead != null) await resumeRead!.future;
      return result;
    },
  );
}

void main() {
  late TestLedger ledger;
  late FencedConnections connections;
  late AgentRuntimeReadAdapter adapter;
  late IssuedAgentConnection issued;
  setUp(() async {
    ledger = await TestLedger.open(
      data: Fx.ledger(
        txs: [
          Fx.tx('cash-entry').copyWith(note: 'cash private note'),
          Fx.tx('bank-entry', account: 'bank').copyWith(note: 'bank private note'),
        ],
      ),
    );
    connections = FencedConnections(ledger.runtime);
    issued = await connections.create(name: 'Synthetic reader', expectedGeneration: 0);
    adapter = AgentRuntimeReadAdapter(ledger.runtime, connections: connections);
  });
  tearDown(() => ledger.close());

  Future<Object?> call({
    String tool = 'orbit_list_transactions',
    String? key,
    int generation = 0,
    Map<String, Object?> args = const {},
  }) =>
      adapter.call(key ?? issued.key, tool, args, expectedGeneration: generation).timeout(const Duration(seconds: 10));
  Future<void> policy({bool hideNotes = false, Set<String> hidden = const {}}) => connections.updateOptions(
    issued.connection.id,
    name: 'Synthetic reader',
    scopes: {AgentScope.read},
    hiddenAccountIds: hidden,
    hideNotes: hideNotes,
    askOnPhone: false,
    expectedGeneration: 0,
  );
  void fenceAuth() {
    connections.authDone = Completer();
    connections.resumeAuth = Completer();
  }

  void clearAuthFence() {
    connections.authDone = null;
    connections.resumeAuth = null;
  }

  test('default off, startup/recovery, bad keys and stale generation refuse before reads', () async {
    await expectLater(call(), throwsA(isA<AgentRefusal>()));
    adapter.setAccessEnabled(true);
    for (final startup in [const StartupRecovering(), const StartupRecoveryFailed('Synthetic recovery')]) {
      ledger.runtime.startup.value = startup;
      await expectLater(call(), throwsA(isA<AgentRefusal>()));
    }
    ledger.runtime.startup.value = const StartupReady();
    await expectLater(call(key: 'invalid'), throwsA(isA<AgentRefusal>()));
    await expectLater(call(generation: 1), throwsA(isA<AgentRefusal>()));
    expect(connections.readCallbacks, 0);
  });

  test('all five tools use the real DAO and each subsequent call sees fresh rows', () async {
    adapter.setAccessEnabled(true);
    for (final tool in ['accounts', 'transactions', 'categories', 'tags', 'recurring']) {
      expect((await call(tool: 'orbit_list_$tool')) is Map, true);
    }
    await ledger.runtime.boundary.mutate(
      () => ledger.db.transaction(
        () => ledger.dao.upsertTx(Fx.tx('cash-entry').copyWith(note: 'updated synthetic note')),
      ),
    );
    expect(jsonEncode(await call()), contains('updated synthetic note'));
    await expectLater(call(tool: 'orbit_commit'), throwsA(isA<AgentRefusal>()));
  });

  test('canonical privacy, argument refusals and persisted scope refusal stay intact', () async {
    await policy(hideNotes: true, hidden: {'bank'});
    adapter.setAccessEnabled(true);
    final result = jsonEncode(await call());
    expect(result, contains('cash-entry'));
    expect(result, isNot(contains('bank-entry')));
    expect(result, isNot(contains('private note')));
    await expectLater(call(args: {'text': 'private'}), throwsA(isA<AgentRefusal>()));
    final row = (await ledger.db.select(ledger.db.agentConnections).get()).single;
    await ledger.runtime.boundary.mutate(
      () => ledger.db.transaction(() async {
        await ledger.db.into(ledger.db.agentConnections).insertOnConflictUpdate(row.copyWith(scopes: '["write"]'));
      }),
    );
    await expectLater(call(), throwsA(isA<AgentRefusal>()));
  });

  test('unexpected malformed DAO data is sanitized while deliberate tool refusals remain intact', () async {
    adapter.setAccessEnabled(true);
    await policy(hideNotes: true);
    await expectLater(
      call(args: {'text': 'private'}),
      throwsA(
        isA<AgentRefusal>().having(
          (e) => e.message,
          'message',
          'Text search is unavailable while notes and descriptions are hidden.',
        ),
      ),
    );
    await ledger.runtime.boundary.mutate(
      () => ledger.db.transaction(
        () => ledger.db.customStatement('UPDATE txs SET originalAmount = ? WHERE id = ?', [
          'synthetic private corruption',
          'cash-entry',
        ]),
      ),
    );
    // The canonical DAO itself fails; this is not a mocked adapter failure.
    await expectLater(ledger.dao.snapshot(), throwsA(isA<TypeError>()));
    await expectLater(
      call(),
      throwsA(isA<AgentRefusal>().having((e) => e.message, 'message', 'Orbit could not complete this read.')),
    );
  });

  test('revocation between authentication and read refuses without invoking the tool', () async {
    adapter.setAccessEnabled(true);
    fenceAuth();
    final pending = call();
    final assertion = expectLater(pending, throwsA(isA<AgentRefusal>()));
    await connections.authDone!.future;
    await connections.revoke(issued.connection.id, expectedGeneration: 0);
    connections.resumeAuth!.complete();
    await assertion;
    expect(connections.readCallbacks, 0);
  });

  test('policy relaxation OR tightening between authentication and read refuses', () async {
    for (final hideBefore in [true, false]) {
      await policy(hideNotes: hideBefore);
      adapter.setAccessEnabled(true);
      fenceAuth();
      final pending = call();
      final assertion = expectLater(pending, throwsA(isA<AgentRefusal>()));
      await connections.authDone!.future;
      await policy(hideNotes: !hideBefore);
      connections.resumeAuth!.complete();
      await assertion;
      clearAuthFence();
    }
    expect(connections.readCallbacks, 0);
  });

  test('disable and re-enable while queued cannot revive an old request', () async {
    adapter.setAccessEnabled(true);
    fenceAuth();
    final pending = call();
    final assertion = expectLater(pending, throwsA(isA<AgentRefusal>()));
    await connections.authDone!.future;
    adapter.setAccessEnabled(false);
    adapter.setAccessEnabled(true);
    connections.resumeAuth!.complete();
    await assertion;
    clearAuthFence();
    expect(connections.readCallbacks, 0);
    expect(await call(), isA<Map<Object?, Object?>>());
  });

  test('queued pre-restore authentication cannot read the replacement dataset', () async {
    adapter.setAccessEnabled(true);
    final snapshot = await ledger.runtime.storage.capture();
    final prepared = await ledger.runtime.gateway.prepare(RestoreCandidate('Synthetic replacement', snapshot, true));
    final entered = Completer<void>(), release = Completer<void>();
    final blocker = ledger.runtime.boundary.read(() async {
      entered.complete();
      await release.future;
    });
    await entered.future;
    final restore = ledger.runtime.gateway.commit(prepared.token); // queues before request auth
    final pending = call();
    final assertion = expectLater(pending, throwsA(isA<AgentRefusal>()));
    release.complete();
    await blocker;
    expect(await restore, isA<RestoreSuccess>());
    await assertion;
    expect(connections.readCallbacks, 0);
    expect(ledger.runtime.datasetGeneration.value, greaterThan(0));
  });

  test('restore queued behind an authorized read waits for completed old-data result', () async {
    adapter.setAccessEnabled(true);
    final snapshot = await ledger.runtime.storage.capture();
    final replacement = snapshot.copyWith(data: snapshot.data.copyWith(txs: [Fx.tx('replacement-entry')]));
    final prepared = await ledger.runtime.gateway.prepare(RestoreCandidate('Synthetic replacement', replacement, true));
    connections.readDone = Completer();
    connections.resumeRead = Completer();
    final pending = call();
    await connections.readDone!.future;
    final restore = ledger.runtime.gateway.commit(prepared.token);
    connections.resumeRead!.complete();
    final oldResult = jsonEncode(await pending);
    expect(oldResult, contains('cash-entry'));
    expect(oldResult, isNot(contains('replacement-entry')));
    connections.readDone = null;
    connections.resumeRead = null;
    expect(await restore, isA<RestoreSuccess>());
    final generation = ledger.runtime.datasetGeneration.value;
    await expectLater(call(generation: generation), throwsA(isA<AgentRefusal>()));
    final fresh = await connections.create(name: 'Fresh synthetic connection', expectedGeneration: generation);
    expect(jsonEncode(await call(key: fresh.key, generation: generation)), contains('replacement-entry'));
  });

  test('a read queued behind a writer sees one fully committed snapshot', () async {
    adapter.setAccessEnabled(true);
    fenceAuth();
    final pending = call();
    await connections.authDone!.future;
    final entered = Completer<void>(), release = Completer<void>();
    final writer = ledger.runtime.boundary.mutate(
      () => ledger.db.transaction(() async {
        await ledger.dao.upsertTx(Fx.tx('cash-entry').copyWith(note: 'new cash'));
        entered.complete();
        await release.future;
        await ledger.dao.upsertTx(Fx.tx('bank-entry', account: 'bank').copyWith(note: 'new bank'));
      }),
    );
    await entered.future;
    connections.resumeAuth!.complete();
    release.complete();
    await writer;
    final result = jsonEncode(await pending);
    expect(result, contains('new cash'));
    expect(result, contains('new bank'));
    expect(result, isNot(contains('private note')));
  });

  test('final gate drops constructed data after access or recovery closes', () async {
    for (final recovery in [false, true]) {
      adapter.setAccessEnabled(true);
      connections.readDone = Completer();
      connections.resumeRead = Completer();
      final pending = call();
      final assertion = expectLater(pending, throwsA(isA<AgentRefusal>()));
      await connections.readDone!.future;
      if (recovery) {
        ledger.runtime.startup.value = const StartupRecovering();
      } else {
        adapter.setAccessEnabled(false);
      }
      connections.resumeRead!.complete();
      await assertion;
      ledger.runtime.startup.value = const StartupReady();
      connections.readDone = null;
      connections.resumeRead = null;
    }
  });

  test('concurrent callers retain independent policy and snapshot contexts without deadlock', () async {
    await policy(hideNotes: true, hidden: {'bank'});
    final second = await connections.create(
      name: 'Other synthetic reader',
      hiddenAccountIds: {'cash'},
      expectedGeneration: 0,
    );
    adapter.setAccessEnabled(true);
    final results = await Future.wait([call(), call(key: second.key), call(), call(key: second.key)]);
    for (var i = 0; i < results.length; i++) {
      final result = jsonEncode(results[i]);
      expect(result, contains(i.isEven ? 'cash-entry' : 'bank-entry'));
      expect(result, isNot(contains(i.isEven ? 'bank-entry' : 'cash-entry')));
      expect(result.contains('private note'), i.isOdd);
    }
  });
}
