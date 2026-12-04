import 'dart:convert';

import 'package:orbit/core/database/orbit_database.dart' show OrbitDatabase, CaptureRecordRow;
import 'package:orbit/features/backup/backup.dart'
    show Finding, RestoreModuleRegistration, RestoreModuleSnapshot, Severity;
import 'package:orbit/features/capture/domain/capture_codec.dart';
import 'package:orbit/shared/ledger/domain/models.dart';

/// Backup module `capture` (PLAN 7.2): `capture_records` only. `capture_events` / `capture_items` stay on
/// the device and a restore leaves them as they were (R1 ruling 2); the repository re-checks open items
/// when the dataset generation changes.
class CaptureModule implements RestoreModuleRegistration {
  CaptureModule(this.db);
  final OrbitDatabase db;
  static const moduleName = CaptureCodec.name;

  @override
  String get name => moduleName;

  @override
  Future<RestoreModuleSnapshot> capture() async {
    final rows = {for (final r in await db.select(db.captureRecords).get()) r.recordKey: r.json};
    CaptureCodec.decode(rows);
    return RestoreModuleSnapshot(moduleName, rows);
  }

  /// A taught format whose source is not in the backup is dropped (reported by [staticFindings]).
  @override
  Future<void> replace(Map<String, String> rows) async {
    final orphans = {for (final p in CaptureCodec.decode(rows).orphanPatterns) CaptureCodec.patternKey(p.id)};
    await db.delete(db.captureRecords).go();
    await db.batch(
      (b) => b.insertAll(db.captureRecords, [
        for (final e in rows.entries)
          if (!orphans.contains(e.key)) CaptureRecordRow(recordKey: e.key, json: e.value),
      ]),
    );
  }

  @override
  Future<Map<String, List<Map<String, dynamic>>>> backupRows() async => {
    moduleName: [for (final v in (await capture()).rows.values) jsonDecode(v) as Map<String, dynamic>],
  };

  @override
  List<Finding> findings(RestoreModuleSnapshot module, OrbitData data) => staticFindings(module, data);

  /// No damaged section can become an empty, successful restore.
  static RestoreModuleSnapshot fromBackup(List<Map<String, dynamic>> records) {
    try {
      final rows = {for (final o in records) CaptureCodec.key(o): jsonEncode(o)};
      if (rows.length != records.length) throw const FormatException('Duplicate capture records.');
      CaptureCodec.decode(rows);
      return RestoreModuleSnapshot(moduleName, rows);
    } catch (_) {
      return _damaged;
    }
  }

  /// A mapping to an account missing (or deleted) in the incoming ledger is a warning: that mapping is not
  /// used until the person maps the card or account again.
  static List<Finding> staticFindings(RestoreModuleSnapshot module, OrbitData data) {
    if (module.findings.isNotEmpty) return module.findings;
    try {
      final config = CaptureCodec.decode(module.rows);
      final live = {
        for (final a in data.accounts)
          if (!a.deleted) a.id,
      };
      final stale = config.mappings.values.where((m) => !live.contains(m.accountId)).toList();
      final orphans = config.orphanPatterns;
      return [
        if (orphans.isNotEmpty)
          Finding(
            'capture_patterns',
            Severity.warning,
            moduleName,
            '${orphans.length} taught message format(s) belong to a source that is not in this backup. '
                'They will not be restored.',
            orphans.length,
            orphans.map((p) => p.id).take(5).toList(),
          ),
        if (stale.isNotEmpty)
          Finding(
            'capture_mappings',
            Severity.warning,
            moduleName,
            '${stale.length} capture account mapping(s) point to an account that is not in this backup. Orbit will ask again.',
            stale.length,
            stale.map((m) => m.hint.code).take(5).toList(),
          ),
      ];
    } catch (_) {
      return _damaged.findings;
    }
  }

  static const _damaged = RestoreModuleSnapshot(
    moduleName,
    {},
    findings: [
      Finding(
        'capture_invalid',
        Severity.blocking,
        moduleName,
        "The backup's automatic capture settings are damaged or unsupported. Restore was blocked.",
        1,
        [],
      ),
    ],
  );
}
