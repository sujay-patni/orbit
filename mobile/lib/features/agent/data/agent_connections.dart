import 'dart:convert';

import 'package:drift/drift.dart' show Value;
import 'package:flutter/foundation.dart';
import 'package:orbit/app/orbit_runtime.dart';
import 'package:orbit/core/database/orbit_database.dart' show OrbitDatabase, AgentConnectionRow;
import 'package:orbit/features/agent/data/agent_keys.dart';
import 'package:orbit/features/agent/domain/mcp/agent_caller.dart';
import 'package:orbit/features/backup/backup.dart' show RestoreMutationBoundary;
import 'package:uuid/uuid.dart';

/// Safe connection metadata: never contains the bearer key or its hash.
class AgentConnection {
  AgentConnection({
    required this.id,
    required this.name,
    required Set<AgentScope> scopes,
    required Set<String> hiddenAccountIds,
    required this.hideNotes,
    required this.askOnPhone,
    required this.createdAt,
    this.lastUsedAt,
    this.revokedAt,
  }) : scopes = Set.unmodifiable(scopes),
       hiddenAccountIds = Set.unmodifiable(hiddenAccountIds);
  final String id, name;
  final Set<AgentScope> scopes;
  final Set<String> hiddenAccountIds;
  final bool hideNotes, askOnPhone;
  final int createdAt;
  final int? lastUsedAt, revokedAt;

  AgentCaller get caller => AgentCaller(
    connectionId: id,
    name: name,
    scopes: scopes,
    hiddenAccountIds: hiddenAccountIds,
    hideNotes: hideNotes,
  );
}

/// The only result that exposes the generated key. Callers display it once; never log or persist it.
class IssuedAgentConnection {
  const IssuedAgentConnection(this.connection, this.key);
  final AgentConnection connection;
  final String key;
}

/// Device-only rows use the existing restore boundary, one transaction and a generation check.
/// No cache, listener, timer or runtime registration. Merely constructing this store enables no access.
class AgentConnectionStore {
  AgentConnectionStore(
    this.db,
    this.boundary,
    this.generation, {
    required this.isReady,
    int Function()? clock,
    String Function()? newId,
  }) : _clock = clock ?? (() => DateTime.now().millisecondsSinceEpoch),
       _newId = newId ?? (() => const Uuid().v4());

  factory AgentConnectionStore.forRuntime(OrbitRuntime runtime) => AgentConnectionStore(
    runtime.db,
    runtime.boundary,
    runtime.datasetGeneration,
    isReady: () => runtime.startup.value is StartupReady,
  );

  final OrbitDatabase db;
  final RestoreMutationBoundary boundary;
  final ValueListenable<int> generation;
  final bool Function() isReady;
  final int Function() _clock;
  final String Function() _newId;

  void _check(int expected) {
    if (!isReady() || generation.value != expected) {
      throw StateError('Orbit data changed or is unavailable. Reopen Agents to continue.');
    }
  }

  Future<T> _mutate<T>(int expected, Future<T> Function() block) => boundary.mutate(
    () => db.transaction(() async {
      _check(expected);
      final result = await block();
      _check(expected);
      return result;
    }),
  );

  Future<List<AgentConnection>> all({required int expectedGeneration}) => boundary.read(() async {
    _check(expectedGeneration);
    final rows = await db.select(db.agentConnections).get();
    final result = [for (final r in rows) _decode(r)];
    result.sort((a, b) => a.id.compareTo(b.id));
    _check(expectedGeneration);
    return result;
  });

  Future<IssuedAgentConnection> create({
    required String name,
    Set<AgentScope> scopes = const {AgentScope.read},
    Set<String> hiddenAccountIds = const {},
    bool hideNotes = false,
    bool askOnPhone = false,
    required int expectedGeneration,
  }) async {
    // Snapshot mutable caller options before the first asynchronous step.
    final options = AgentConnection(
      id: _newId(),
      name: name.trim(),
      scopes: scopes,
      hiddenAccountIds: hiddenAccountIds,
      hideNotes: hideNotes,
      askOnPhone: askOnPhone,
      createdAt: _clock(),
    );
    final key = AgentKeys.generate(), hash = await AgentKeys.hash(key);
    final row = _row(options, hash);
    _decode(row);
    await _mutate(expectedGeneration, () async {
      await db.into(db.agentConnections).insert(row);
    });
    return IssuedAgentConnection(options, key);
  }

  Future<void> updateOptions(
    String id, {
    required String name,
    required Set<AgentScope> scopes,
    required Set<String> hiddenAccountIds,
    required bool hideNotes,
    required bool askOnPhone,
    required int expectedGeneration,
  }) {
    final copiedScopes = Set<AgentScope>.of(scopes), copiedAccounts = Set<String>.of(hiddenAccountIds);
    return _mutate(expectedGeneration, () async {
      final row = await _find(id);
      if (row == null) throw StateError('Agent connection no longer exists.');
      final old = _decode(row);
      if (old.revokedAt != null) throw StateError('Agent connection was revoked.');
      final updated = AgentConnection(
        id: old.id,
        name: name.trim(),
        scopes: copiedScopes,
        hiddenAccountIds: copiedAccounts,
        hideNotes: hideNotes,
        askOnPhone: askOnPhone,
        createdAt: old.createdAt,
        lastUsedAt: old.lastUsedAt,
      );
      final next = _row(updated, row.keyHash);
      _decode(next);
      await db.into(db.agentConnections).insertOnConflictUpdate(next);
    });
  }

  Future<bool> revoke(String id, {required int expectedGeneration}) => _mutate(expectedGeneration, () async {
    final row = await _find(id);
    if (row == null) return false;
    final connection = _decode(row);
    if (connection.revokedAt != null) return false;
    final at = _operationalTime(connection);
    final updated = row.copyWith(revokedAt: Value(at));
    _decode(updated);
    await db.into(db.agentConnections).insertOnConflictUpdate(updated);
    return true;
  });

  /// Explicit opt-in required. Returns current options (including askOnPhone) for the future dispatcher.
  /// Never grants access on startup/recovery/generation errors or malformed stored data.
  Future<AgentConnection?> authenticate(
    String? key, {
    bool accessEnabled = false,
    required int expectedGeneration,
  }) async {
    if (!accessEnabled || key == null || !AgentKeys.validKey(key)) return null;
    final digest = await AgentKeys.hash(key);
    try {
      return await _mutate(expectedGeneration, () async {
        return _authenticateLocked(digest, touchUsage: true);
      });
    } on FormatException {
      return null;
    } on StateError {
      return null;
    }
  }

  /// Trusted runtime reads only: caller has already authenticated outside this non-reentrant lock.
  /// Current key/policy are checked again before reading; no authentication usage write occurs here.
  Future<T> readAuthenticated<T>(
    String key, {
    required AgentConnection expectedConnection,
    required int expectedGeneration,
    required bool Function() accessAllowed,
    required Future<T> Function(AgentConnection current) read,
  }) async {
    final digest = await AgentKeys.hash(key);
    return boundary.read(() async {
      void check() {
        _check(expectedGeneration);
        if (!accessAllowed()) throw const AgentRefusal('Agent access changed. Retry the request.');
      }

      check();
      final current = await _authenticateLocked(digest, touchUsage: false);
      if (current == null || !_samePolicy(current, expectedConnection)) {
        throw const AgentRefusal('Agent connection changed. Retry the request.');
      }
      check();
      final result = await read(current);
      check();
      return result;
    });
  }

  /// For a block that already holds the mutation boundary (`store.atomic` / `store.check`): the connection
  /// [expected] as it is now, or null if it is gone, revoked or its policy changed since authentication.
  Future<AgentConnection?> currentInBlock(AgentConnection expected) async {
    final row = await _find(expected.id);
    if (row == null) return null;
    final current = _decode(row);
    if (current.revokedAt != null || !_samePolicy(current, expected)) return null;
    return current;
  }

  Future<AgentConnection?> _authenticateLocked(String digest, {required bool touchUsage}) async {
    final rows = await db.select(db.agentConnections).get();
    for (final row in rows) {
      if (!AgentKeys.sameHash(digest, row.keyHash)) continue;
      final connection = _decode(row);
      if (connection.revokedAt != null) return null;
      if (!touchUsage) return connection;
      final updated = row.copyWith(lastUsedAt: Value(_operationalTime(connection)));
      final current = _decode(updated);
      await db.into(db.agentConnections).insertOnConflictUpdate(updated);
      return current;
    }
    return null;
  }

  static bool _samePolicy(AgentConnection a, AgentConnection b) =>
      a.id == b.id &&
      a.createdAt == b.createdAt &&
      a.name == b.name &&
      a.hideNotes == b.hideNotes &&
      a.askOnPhone == b.askOnPhone &&
      a.scopes.length == b.scopes.length &&
      a.scopes.containsAll(b.scopes) &&
      a.hiddenAccountIds.length == b.hiddenAccountIds.length &&
      a.hiddenAccountIds.containsAll(b.hiddenAccountIds);

  int _operationalTime(AgentConnection connection) {
    final now = _clock();
    final prior = connection.lastUsedAt ?? connection.createdAt;
    return now > prior ? now : prior;
  }

  Future<AgentConnectionRow?> _find(String id) =>
      (db.select(db.agentConnections)..where((r) => r.id.equals(id))).getSingleOrNull();

  static AgentConnectionRow _row(AgentConnection c, String hash) => AgentConnectionRow(
    id: c.id,
    name: c.name,
    scopes: jsonEncode(c.scopes.map((s) => s.name).toList()..sort()),
    hiddenAccountIds: jsonEncode(c.hiddenAccountIds.toList()..sort()),
    hideNotes: c.hideNotes ? 1 : 0,
    askOnPhone: c.askOnPhone ? 1 : 0,
    keyHash: hash,
    createdAt: c.createdAt,
    lastUsedAt: c.lastUsedAt,
    revokedAt: c.revokedAt,
  );

  static Never _invalid() => throw const FormatException('Stored agent connection is invalid.');
  static Set<String> _strings(String raw) {
    final Object? value;
    try {
      value = jsonDecode(raw);
    } on FormatException {
      return _invalid();
    }
    if (value is! List || value.any((e) => e is! String || e.trim().isEmpty || e.length > 2000)) _invalid();
    final result = value.cast<String>().toSet();
    if (result.length != value.length) _invalid();
    return result;
  }

  static AgentConnection _decode(AgentConnectionRow r) {
    final names = _strings(r.scopes), hidden = _strings(r.hiddenAccountIds);
    if (!names.contains('read') ||
        names.any((s) => !AgentScope.values.any((v) => v.name == s)) ||
        r.id.trim().isEmpty ||
        r.id.length > 2000 ||
        r.name.trim().isEmpty ||
        r.name.length > 2000 ||
        !AgentKeys.validHash(r.keyHash) ||
        !{0, 1}.contains(r.hideNotes) ||
        !{0, 1}.contains(r.askOnPhone) ||
        r.createdAt < 0 ||
        (r.lastUsedAt != null && r.lastUsedAt! < r.createdAt) ||
        (r.revokedAt != null &&
            (r.revokedAt! < r.createdAt || (r.lastUsedAt != null && r.revokedAt! < r.lastUsedAt!)))) {
      _invalid();
    }
    return AgentConnection(
      id: r.id,
      name: r.name,
      scopes: {for (final n in names) AgentScope.values.byName(n)},
      hiddenAccountIds: hidden,
      hideNotes: r.hideNotes == 1,
      askOnPhone: r.askOnPhone == 1,
      createdAt: r.createdAt,
      lastUsedAt: r.lastUsedAt,
      revokedAt: r.revokedAt,
    );
  }
}
