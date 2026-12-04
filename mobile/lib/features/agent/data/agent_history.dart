import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:orbit/core/database/orbit_database.dart' show AgentHistoryRow, OrbitDatabase;
import 'package:orbit/features/backup/backup.dart'
    show Finding, RestoreModuleRegistration, RestoreModuleSnapshot, Severity;
import 'package:orbit/shared/ledger/domain/models.dart';

/// One change an agent made through Orbit's Agent API (F11), with what it needs to be undone.
///
/// [before] / [after] are plain JSON values chosen by the tool that made the change (for example the
/// entry fields before and after an edit); the history only stores and returns them.
class AgentChange {
  const AgentChange({
    required this.id,
    required this.connectionId,
    required this.connectionName,
    required this.tool,
    required this.requestKey,
    required this.summary,
    required this.entryIds,
    required this.before,
    required this.after,
    required this.createdAt,
    this.undoneAt,
    this.undoOf,
  });

  final String id;
  final String connectionId;

  /// The connection's name when the change was made; kept after the connection is revoked or renamed.
  final String connectionName;
  final String tool;
  final String requestKey;

  /// One plain-language line, e.g. "Added expense ₹450, Food → Lunch, HDFC Card, 10 Nov".
  final String summary;
  final List<String> entryIds;
  final Object? before;
  final Object? after;

  /// Milliseconds since the epoch.
  final int createdAt;
  final int? undoneAt;

  /// Set on the history row of an undo: the id of the change it undid.
  final String? undoOf;

  bool get undone => undoneAt != null;

  AgentChange markUndone(int at) => AgentChange(
    id: id,
    connectionId: connectionId,
    connectionName: connectionName,
    tool: tool,
    requestKey: requestKey,
    summary: summary,
    entryIds: entryIds,
    before: before,
    after: after,
    createdAt: createdAt,
    undoneAt: at,
    undoOf: undoOf,
  );

  @override
  bool operator ==(Object other) =>
      other is AgentChange && jsonEncode(AgentHistoryCodec.toJson(other)) == jsonEncode(AgentHistoryCodec.toJson(this));

  @override
  int get hashCode => jsonEncode(AgentHistoryCodec.toJson(this)).hashCode;
}

/// Strict codec for the `agent_history` module: exact field set, no coercion.
abstract final class AgentHistoryCodec {
  static const _fields = {
    'id',
    'connectionId',
    'connectionName',
    'tool',
    'requestKey',
    'summary',
    'entryIds',
    'before',
    'after',
    'createdAt',
    'undoneAt',
    'undoOf',
  };
  static const maxText = 2000;

  static Map<String, Object?> toJson(AgentChange c) => {
    'id': c.id,
    'connectionId': c.connectionId,
    'connectionName': c.connectionName,
    'tool': c.tool,
    'requestKey': c.requestKey,
    'summary': c.summary,
    'entryIds': c.entryIds,
    'before': c.before,
    'after': c.after,
    'createdAt': c.createdAt,
    'undoneAt': c.undoneAt,
    'undoOf': c.undoOf,
  };

  static AgentChange fromJson(Map<String, dynamic> o) {
    if (o.length != _fields.length || !o.keys.every(_fields.contains)) _fail('Missing or unsupported history fields.');
    final ids = o['entryIds'];
    if (ids is! List || !ids.every((e) => e is String && e.isNotEmpty)) _fail('Invalid entryIds');
    final c = AgentChange(
      id: _text(o, 'id'),
      connectionId: _text(o, 'connectionId'),
      connectionName: _text(o, 'connectionName'),
      tool: _text(o, 'tool'),
      requestKey: _text(o, 'requestKey'),
      summary: _text(o, 'summary'),
      entryIds: List.unmodifiable(ids.cast<String>()),
      before: o['before'],
      after: o['after'],
      createdAt: _time(o['createdAt'], 'createdAt')!,
      undoneAt: _time(o['undoneAt'], 'undoneAt', nullable: true),
      undoOf: o['undoOf'] == null ? null : _text(o, 'undoOf'),
    );
    validate(c);
    return c;
  }

  /// Rules every stored row keeps, checked on write and on restore.
  static void validate(AgentChange c) {
    for (final t in [c.id, c.connectionId, c.connectionName, c.tool, c.requestKey, c.summary]) {
      if (t.trim().isEmpty || t.length > maxText) _fail('Invalid history text');
    }
    if (c.entryIds.any((id) => id.trim().isEmpty || id.length > maxText)) _fail('Invalid entry id');
    if (c.entryIds.toSet().length != c.entryIds.length) _fail('Duplicate entry ids');
    if (c.createdAt < 0 || (c.undoneAt != null && c.undoneAt! < c.createdAt)) _fail('Invalid history time');
    if (c.undoOf != null && (c.undoOf!.trim().isEmpty || c.undoOf!.length > maxText || c.undoOf == c.id)) {
      _fail('Invalid undo reference');
    }
  }

  static Never _fail(String m) => throw FormatException(m);
  static String _text(Map<String, dynamic> o, String k) {
    final v = o[k];
    return v is String ? v : _fail('Invalid text field: $k');
  }

  static int? _time(Object? v, String k, {bool nullable = false}) {
    if (v == null && nullable) return null;
    return v is int ? v : _fail('Invalid integer field: $k');
  }
}

/// Reads and writes `agent_history`. Writes never open their own transaction: the caller runs them inside
/// the same transaction as the change they describe (saving contract `store.atomic`), so a change can never
/// exist without its history row.
class AgentHistoryStore {
  AgentHistoryStore(this.db);
  final OrbitDatabase db;

  static const maxPage = 200;

  Future<void> insert(AgentChange c) async {
    AgentHistoryCodec.validate(c);
    await db.into(db.agentHistory).insert(_row(c));
  }

  /// Marks [id] undone at [at]. Returns false if there is no such row or it is already undone.
  Future<bool> markUndone(String id, int at) async {
    final c = await byId(id);
    if (c == null || c.undone) return false;
    final updated = c.markUndone(at);
    AgentHistoryCodec.validate(updated);
    await db.into(db.agentHistory).insertOnConflictUpdate(_row(updated));
    return true;
  }

  Future<AgentChange?> byId(String id) async {
    final r = await (db.select(db.agentHistory)..where((t) => t.id.equals(id))).getSingleOrNull();
    return r == null ? null : _decode(r);
  }

  /// Newest first. [beforeCreatedAt] / [beforeId] continue a previous page (keyset paging).
  Future<List<AgentChange>> page({int limit = 50, int? beforeCreatedAt, String? beforeId}) async {
    final n = limit.clamp(1, maxPage);
    final q = db.select(db.agentHistory)
      ..orderBy([(t) => OrderingTerm.desc(t.createdAt), (t) => OrderingTerm.desc(t.id)])
      ..limit(n);
    if (beforeCreatedAt != null) {
      final id = beforeId ?? '';
      q.where(
        (t) =>
            t.createdAt.isSmallerThanValue(beforeCreatedAt) |
            (t.createdAt.equals(beforeCreatedAt) & t.id.isSmallerThanValue(id)),
      );
    }
    return [for (final r in await q.get()) _decode(r)];
  }

  static AgentHistoryRow _row(AgentChange c) =>
      AgentHistoryRow(id: c.id, createdAt: c.createdAt, json: jsonEncode(AgentHistoryCodec.toJson(c)));

  static AgentChange _decode(AgentHistoryRow r) {
    final c = AgentHistoryCodec.fromJson(jsonDecode(r.json) as Map<String, dynamic>);
    if (c.id != r.id || c.createdAt != r.createdAt) throw const FormatException('Agent history row mismatch');
    return c;
  }
}

/// Portable module `agent_history` (R1 rulings §7 / allocation). Connections and keys are never in a backup
/// (`agent_connections` is device-only); only this history travels.
class AgentHistoryModule implements RestoreModuleRegistration {
  AgentHistoryModule(this.db);
  final OrbitDatabase db;
  static const moduleName = 'agent_history';

  @override
  String get name => moduleName;

  Future<List<AgentChange>> _all() async => [
    for (final r in await (db.select(db.agentHistory)..orderBy([(t) => OrderingTerm.asc(t.id)])).get())
      AgentHistoryStore._decode(r),
  ];

  @override
  Future<RestoreModuleSnapshot> capture() async {
    final captured = rows(await _all());
    decodeRows(captured);
    return RestoreModuleSnapshot(moduleName, captured);
  }

  @override
  Future<void> replace(Map<String, String> rows) async {
    final changes = decodeRows(rows);
    await db.delete(db.agentHistory).go();
    await db.batch((b) => b.insertAll(db.agentHistory, [for (final c in changes) AgentHistoryStore._row(c)]));
  }

  @override
  List<Finding> findings(RestoreModuleSnapshot module, OrbitData data) => staticFindings(module, data);

  @override
  Future<Map<String, List<Map<String, dynamic>>>> backupRows() async => {
    moduleName: [for (final raw in (await capture()).rows.values) jsonDecode(raw) as Map<String, dynamic>],
  };

  static Map<String, String> rows(List<AgentChange> changes) => {
    for (final c in changes) c.id: jsonEncode(AgentHistoryCodec.toJson(c)),
  };

  static List<AgentChange> decodeRows(Map<String, String> rows) {
    final out = <AgentChange>[];
    rows.forEach((key, raw) {
      final o = jsonDecode(raw);
      if (o is! Map<String, dynamic>) throw const FormatException('A history record must be an object');
      final c = AgentHistoryCodec.fromJson(o);
      if (c.id != key) throw const FormatException('History record ID mismatch');
      out.add(c);
    });
    final ids = {for (final c in out) c.id};
    if (!out.every((c) => c.undoOf == null || ids.contains(c.undoOf))) {
      throw const FormatException('An undo refers to a missing change');
    }
    return out;
  }

  static RestoreModuleSnapshot fromBackup(List<Map<String, dynamic>> objects) {
    try {
      final changes = [for (final o in objects) AgentHistoryCodec.fromJson(o)];
      final r = rows(changes);
      if (r.length != objects.length) throw const FormatException('Duplicate history records');
      decodeRows(r);
      return RestoreModuleSnapshot(moduleName, r);
    } catch (e) {
      return RestoreModuleSnapshot(
        moduleName,
        const {},
        findings: [
          Finding(
            'agent_history_invalid',
            Severity.blocking,
            moduleName,
            "The backup's agent history is damaged: ${e is FormatException ? e.message : e}",
            objects.length,
            const [],
          ),
        ],
      );
    }
  }

  /// History is a record of what happened; entries it names may have been changed or deleted since, so the
  /// incoming ledger is not checked against it. Undo re-checks everything at the time.
  static List<Finding> staticFindings(RestoreModuleSnapshot module, OrbitData data) => module.findings;
}
