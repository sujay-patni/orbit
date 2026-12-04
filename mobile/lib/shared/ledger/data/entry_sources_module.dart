import 'dart:convert';

import 'package:orbit/core/database/orbit_dao.dart';
import 'package:orbit/core/database/orbit_database.dart' show OrbitDatabase, EntrySourceRow;
import 'package:orbit/features/backup/data/data_integrity.dart';
import 'package:orbit/features/backup/data/restore_preview.dart';
import 'package:orbit/features/backup/data/restore_storage.dart';
import 'package:orbit/shared/ledger/domain/entry_sources.dart';
import 'package:orbit/shared/ledger/domain/models.dart';

/// Portable source identities. A missing module clears them; damaged rows block replacement.
class EntrySourcesModule implements RestoreModuleRegistration {
  EntrySourcesModule(this.db);
  final OrbitDatabase db;
  static const moduleName = 'entry_sources';
  @override
  String get name => moduleName;

  static String _key(SourceRecord r) => jsonEncode([r.kind, r.externalId]);
  static Map<String, dynamic> _json(SourceRecord r) => {
    'kind': r.kind,
    'externalId': r.externalId,
    'revision': r.revision,
    'txIds': r.txIds,
    'updatedAt': r.updatedAt,
  };

  static SourceRecord _decode(Map<String, dynamic> row) {
    const keys = {'kind', 'externalId', 'revision', 'txIds', 'updatedAt'};
    if (row.length != keys.length ||
        !row.keys.every(keys.contains) ||
        row['kind'] is! String ||
        (row['kind'] as String).isEmpty ||
        row['externalId'] is! String ||
        (row['externalId'] as String).isEmpty ||
        row['revision'] is! int ||
        (row['revision'] as int) < 1 ||
        row['updatedAt'] is! int) {
      throw const FormatException('Invalid entry source.');
    }
    final ids = SourceRecord.decodeIds(jsonEncode(row['txIds']));
    if (ids.toSet().length != ids.length) throw const FormatException('Duplicate source entry.');
    return SourceRecord(
      kind: row['kind'] as String,
      externalId: row['externalId'] as String,
      revision: row['revision'] as int,
      txIds: ids,
      updatedAt: row['updatedAt'] as int,
    );
  }

  static List<SourceRecord> _records(Map<String, String> rows) => [
    for (final e in rows.entries)
      () {
        final r = _decode(jsonDecode(e.value) as Map<String, dynamic>);
        if (_key(r) != e.key) throw const FormatException('Source identity mismatch.');
        return r;
      }(),
  ];

  Future<List<SourceRecord>> _all() async => [
    for (final r in await db.select(db.entrySources).get())
      SourceRecord(
        kind: r.kind,
        externalId: r.externalId,
        revision: r.revision,
        txIds: SourceRecord.decodeIds(r.txIds),
        updatedAt: r.updatedAt,
      ),
  ];

  @override
  Future<RestoreModuleSnapshot> capture() async =>
      RestoreModuleSnapshot(name, {for (final r in await _all()) _key(r): jsonEncode(_json(r))});

  @override
  Future<Map<String, List<Map<String, dynamic>>>> backupRows() async => {
    name: [for (final r in await _all()) _json(r)],
  };

  static RestoreModuleSnapshot fromBackup(List<Map<String, dynamic>> rows) {
    try {
      final records = rows.map(_decode).toList();
      final encoded = {for (final r in records) _key(r): jsonEncode(_json(r))};
      if (encoded.length != records.length) throw const FormatException('Duplicate source identity.');
      return RestoreModuleSnapshot(moduleName, encoded);
    } catch (_) {
      return const RestoreModuleSnapshot(
        moduleName,
        {},
        findings: [
          Finding(
            'entry_sources_invalid',
            Severity.blocking,
            moduleName,
            'The backup’s entry sources are damaged.',
            1,
            [],
          ),
        ],
      );
    }
  }

  static List<Finding> staticFindings(RestoreModuleSnapshot module, OrbitData data) => module.findings;
  @override
  List<Finding> findings(RestoreModuleSnapshot module, OrbitData data) => staticFindings(module, data);

  @override
  Future<void> replace(Map<String, String> rows) async {
    final decoded = _records(rows); // Validate before deleting anything (including journal replay).
    final dao = OrbitDao(db);
    final known = {for (final t in (await dao.snapshot()).txs) t.id, for (final t in await dao.allTrash()) t.id};
    final records = EntrySources.afterRestore(decoded, known);
    await db.delete(db.entrySources).go();
    for (final r in records) {
      await db
          .into(db.entrySources)
          .insert(
            EntrySourceRow(
              kind: r.kind,
              externalId: r.externalId,
              revision: r.revision,
              txIds: SourceRecord.encodeIds(r.txIds),
              updatedAt: r.updatedAt,
            ),
          );
    }
  }
}
