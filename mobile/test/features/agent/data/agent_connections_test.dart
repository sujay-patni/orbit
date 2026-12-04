import 'dart:async';
import 'dart:convert';

import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/core/database/orbit_database.dart';
import 'package:orbit/features/agent/data/agent_connections.dart';
import 'package:orbit/features/agent/data/agent_keys.dart';
import 'package:orbit/features/agent/domain/mcp/agent_caller.dart';
import 'package:orbit/features/backup/data/restore_coordinator.dart';

import '../../../support/ledger_fixture.dart';

void main() {
  late OrbitDatabase db;
  late RestoreMutationBoundary boundary;
  late ValueNotifier<int> generation;
  late AgentConnectionStore store;
  late int now;
  late bool ready;
  var ids = 0;
  setUp(() {
    db = OrbitDatabase(NativeDatabase.memory());
    boundary = RestoreMutationBoundary();
    generation = ValueNotifier(0);
    now = 1000;
    ready = true;
    store = AgentConnectionStore(
      db,
      boundary,
      generation,
      isReady: () => ready,
      clock: () => now,
      newId: () => 'synthetic-${ids++}',
    );
  });
  tearDown(() async {
    await db.close();
    generation.dispose();
  });
  Future<IssuedAgentConnection> create() => store.create(name: 'Synthetic agent', expectedGeneration: 0);
  Future<AgentConnection?> authenticate(String key, {bool enabled = true, int expected = 0}) =>
      store.authenticate(key, accessEnabled: enabled, expectedGeneration: expected);

  test('256-bit keys are canonical, distinct and stored only as SHA-256 hashes', () async {
    final issued = await create(), other = await create();
    expect(issued.key == other.key, false);
    expect(AgentKeys.validKey(issued.key), true);
    expect(base64Url.decode('${issued.key}=').length, 32);
    final rows = await db.select(db.agentConnections).get();
    final stored = rows.singleWhere((r) => r.id == issued.connection.id);
    expect(stored.keyHash.length, 64);
    expect(rows.any((r) => r.toJson().values.contains(issued.key)), false);
    expect(await AgentKeys.verify(issued.key, stored.keyHash), true);
    expect(await AgentKeys.verify(other.key, stored.keyHash), false);
    expect(AgentKeys.sameHash(stored.keyHash, stored.keyHash), true);
    expect(AgentKeys.sameHash(stored.keyHash, '0' * 64), false);
  });

  test('invalid key encodings and hashes refuse without storage writes', () async {
    for (final key in ['', 'x', 'a' * 43, '${AgentKeys.generate()}=', ' ' * 43]) {
      expect(await authenticate(key), isNull);
    }
    for (final hash in ['invalid', 'a' * 63, 'A' * 64, '${'a' * 64}\n']) {
      expect(await AgentKeys.verify(AgentKeys.generate(), hash), false);
    }
    expect(await store.all(expectedGeneration: 0), isEmpty);
  });

  test('disabled by default; readiness gates authentication and creation', () async {
    final issued = await create();
    expect(await store.authenticate(issued.key, expectedGeneration: 0), isNull);
    expect(await authenticate(issued.key, enabled: false), isNull);
    ready = false;
    expect(await authenticate(issued.key), isNull);
    await expectLater(create(), throwsStateError);
    ready = true;
    expect((await db.select(db.agentConnections).get()).single.lastUsedAt, isNull);
    expect((await authenticate(issued.key))!.scopes, {AgentScope.read});
  });

  test('scope and privacy options persist, refresh on every authentication, and stay immutable', () async {
    final issued = await create();
    final scopes = {AgentScope.read, AgentScope.write, AgentScope.trash};
    final hidden = {'synthetic-hidden'};
    final update = store.updateOptions(
      issued.connection.id,
      name: 'Renamed',
      scopes: scopes,
      hiddenAccountIds: hidden,
      hideNotes: true,
      askOnPhone: true,
      expectedGeneration: 0,
    );
    scopes.clear();
    hidden.clear();
    await update;
    now = 2000;
    final c = (await authenticate(issued.key))!;
    expect(c.name, 'Renamed');
    expect(c.scopes, {AgentScope.read, AgentScope.write, AgentScope.trash});
    expect(c.caller.hiddenAccountIds, {'synthetic-hidden'});
    expect(c.caller.hideNotes, true);
    expect(c.askOnPhone, true);
    expect(c.lastUsedAt, now);
    expect(c.scopes.clear, throwsUnsupportedError);
  });

  test('Trash permission is independent and never implicitly grants write scope', () async {
    final issued = await store.create(
      name: 'Synthetic trash permission',
      scopes: {AgentScope.read, AgentScope.trash},
      expectedGeneration: 0,
    );
    final c = (await authenticate(issued.key))!;
    expect(c.caller.may(AgentScope.trash), true);
    expect(c.caller.may(AgentScope.write), false);
  });

  test('revocation is immediate and permanent for this key', () async {
    final issued = await create();
    await authenticate(issued.key);
    now = 2000;
    expect(await store.revoke(issued.connection.id, expectedGeneration: 0), true);
    expect(await authenticate(issued.key), isNull);
    expect(await store.revoke(issued.connection.id, expectedGeneration: 0), false);
    expect(await store.revoke('missing', expectedGeneration: 0), false);
    await expectLater(
      store.updateOptions(
        issued.connection.id,
        name: 'Revive',
        scopes: {AgentScope.read},
        hiddenAccountIds: {},
        hideNotes: false,
        askOnPhone: false,
        expectedGeneration: 0,
      ),
      throwsStateError,
    );
  });

  test('authentication timestamps and revocation survive backward wall-clock movement', () async {
    final issued = await create();
    now = 3000;
    expect((await authenticate(issued.key))!.lastUsedAt, 3000);
    now = 100;
    expect((await authenticate(issued.key))!.lastUsedAt, 3000);
    expect(await store.revoke(issued.connection.id, expectedGeneration: 0), true);
    final revoked = (await store.all(expectedGeneration: 0)).single;
    expect(revoked.revokedAt, 3000);
    expect(await authenticate(issued.key), isNull);
    final second = await store.create(name: 'Synthetic unused', expectedGeneration: 0);
    now = 0;
    expect(await store.revoke(second.connection.id, expectedGeneration: 0), true);
    expect(await authenticate(second.key), isNull);
  });

  test('bad options fail atomically without changing the existing connection', () async {
    final issued = await create();
    for (final scopes in <Set<AgentScope>>[
      {},
      {AgentScope.write},
      {AgentScope.trash},
    ]) {
      await expectLater(
        store.updateOptions(
          issued.connection.id,
          name: 'Invalid',
          scopes: scopes,
          hiddenAccountIds: {},
          hideNotes: false,
          askOnPhone: false,
          expectedGeneration: 0,
        ),
        throwsFormatException,
      );
    }
    expect((await authenticate(issued.key))!.name, 'Synthetic agent');
    await expectLater(store.create(name: ' ', expectedGeneration: 0), throwsFormatException);
    expect(await store.all(expectedGeneration: 0), hasLength(1));
  });

  test('malformed persisted policies never authenticate or silently broaden permission', () async {
    final issued = await create();
    final original = (await db.select(db.agentConnections).get()).single;
    for (final bad in [
      original.copyWith(scopes: '[]'),
      original.copyWith(scopes: '["read","unknown"]'),
      original.copyWith(scopes: '["read","read"]'),
      original.copyWith(hiddenAccountIds: '[1]'),
      original.copyWith(hiddenAccountIds: '{}'),
      original.copyWith(hideNotes: 2),
      original.copyWith(askOnPhone: -1),
      original.copyWith(name: ''),
      original.copyWith(createdAt: -1),
      original.copyWith(lastUsedAt: const Value(0)),
      original.copyWith(keyHash: 'not a digest'),
    ]) {
      await db.delete(db.agentConnections).go();
      await db.into(db.agentConnections).insert(bad);
      expect(await authenticate(issued.key), isNull);
      await expectLater(store.all(expectedGeneration: 0), throwsFormatException);
    }
    await db.delete(db.agentConnections).go();
    await db.into(db.agentConnections).insert(original);
    expect(await authenticate(issued.key), isNotNull);
  });

  test('real restore clears credentials and an existing store cannot reuse them', () async {
    final ledger = await TestLedger.open();
    try {
      final live = AgentConnectionStore.forRuntime(ledger.runtime);
      final issued = await live.create(name: 'Synthetic restore test', expectedGeneration: 0);
      final snapshot = await ledger.runtime.storage.capture();
      final prepared = await ledger.runtime.gateway.prepare(RestoreCandidate('Synthetic backup', snapshot, true));
      expect(await ledger.runtime.gateway.commit(prepared.token), isA<RestoreSuccess>());
      expect(ledger.runtime.datasetGeneration.value, greaterThan(0));
      expect(
        await live.authenticate(
          issued.key,
          accessEnabled: true,
          expectedGeneration: ledger.runtime.datasetGeneration.value,
        ),
        isNull,
      );
      expect(await live.all(expectedGeneration: ledger.runtime.datasetGeneration.value), isEmpty);
    } finally {
      await ledger.close();
    }
  });

  test('queued work from before restore is refused and cleared credentials stay cleared', () async {
    final issued = await create();
    final entered = Completer<void>(), release = Completer<void>();
    final restore = boundary.mutate(() async {
      entered.complete();
      await release.future;
      await db.transaction(() async {
        await db.delete(db.agentConnections).go();
      });
      generation.value++;
    });
    await entered.future;
    final pendingCreate = create();
    final pendingAuth = authenticate(issued.key);
    final pendingRevoke = store.revoke(issued.connection.id, expectedGeneration: 0);
    final checkCreate = expectLater(pendingCreate, throwsStateError);
    final checkRevoke = expectLater(pendingRevoke, throwsStateError);
    release.complete();
    await restore;
    await checkCreate;
    await checkRevoke;
    expect(await pendingAuth, isNull);
    expect(await store.all(expectedGeneration: 1), isEmpty);
    expect(await authenticate(issued.key, expected: 1), isNull);
  });
}
