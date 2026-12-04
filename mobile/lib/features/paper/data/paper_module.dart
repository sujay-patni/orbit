import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:orbit/core/database/orbit_database.dart';
import 'package:orbit/features/backup/backup.dart'
    show Finding, RestoreModuleRegistration, RestoreModuleSnapshot, Severity;
import 'package:orbit/features/paper/domain/paper_model.dart';
import 'package:orbit/shared/ledger/domain/models.dart';

/// Backup / restore of `paper_records` (PLAN §6.2). Self-contained: paper never refers to the ledger, so
/// the only thing that can block a restore here is a damaged paper section. An old backup without the
/// section restores with no practice portfolios.
class PaperModule implements RestoreModuleRegistration {
  PaperModule(this.db);
  final OrbitDatabase db;
  static const moduleName = PaperCodec.moduleName;

  @override
  String get name => moduleName;

  static Future<Map<String, String>> readRows(OrbitDatabase db) async => {
    for (final r in await (db.select(db.paperRecords)..orderBy([(t) => OrderingTerm.asc(t.recordKey)])).get())
      r.recordKey: r.json,
  };

  /// Decoded live data; throws [FormatException] when damaged.
  static Future<PaperSnapshot> read(OrbitDatabase db) async => PaperCodec.decodeRows(await readRows(db));

  /// Replaces the table with [snapshot]. Runs inside the caller's boundary and transaction.
  static Future<void> write(OrbitDatabase db, PaperSnapshot snapshot) async {
    final rows = {for (final r in snapshot.records) r.key: PaperCodec.encode(r)};
    final existing = await readRows(db);
    final stale = existing.keys.where((k) => !rows.containsKey(k)).toList();
    if (stale.isNotEmpty) await (db.delete(db.paperRecords)..where((t) => t.recordKey.isIn(stale))).go();
    final changed = [
      for (final e in rows.entries)
        if (existing[e.key] != e.value) PaperRecordRow(recordKey: e.key, json: e.value),
    ];
    if (changed.isNotEmpty) {
      await db.batch((b) => b.insertAllOnConflictUpdate(db.paperRecords, changed.map((r) => r.toCompanion(false))));
    }
  }

  @override
  Future<RestoreModuleSnapshot> capture() async {
    final rows = await readRows(db);
    final snapshot = RestoreModuleSnapshot(moduleName, rows);
    try {
      PaperCodec.decodeRows(rows);
      return snapshot;
    } on FormatException {
      return RestoreModuleSnapshot(moduleName, rows, findings: const [_damaged]);
    }
  }

  @override
  Future<void> replace(Map<String, String> rows) async {
    final snapshot = PaperCodec.decodeRows(rows); // Validate everything before deleting anything.
    await db.delete(db.paperRecords).go();
    await write(db, snapshot);
  }

  @override
  Future<Map<String, List<Map<String, dynamic>>>> backupRows() async {
    final snapshot = await capture();
    if (snapshot.findings.isNotEmpty) throw StateError('Practice portfolios need review before backup.');
    return {
      name: [for (final json in snapshot.rows.values) jsonDecode(json) as Map<String, dynamic>],
    };
  }

  static RestoreModuleSnapshot fromBackup(List<Map<String, dynamic>> rows) {
    try {
      final records = [for (final row in rows) PaperCodec.fromJson(row)];
      final snapshot = PaperCodec.build(records);
      return RestoreModuleSnapshot(moduleName, {for (final r in snapshot.records) r.key: PaperCodec.encode(r)});
    } on FormatException {
      return const RestoreModuleSnapshot(moduleName, {}, findings: [_damaged]);
    }
  }

  static const _damaged = Finding(
    'paper_integrity',
    Severity.blocking,
    moduleName,
    'The practice portfolios are damaged. Restore was not started.',
    1,
    [],
  );

  static List<Finding> staticFindings(RestoreModuleSnapshot module, OrbitData data) {
    if (module.findings.isNotEmpty) return module.findings;
    try {
      PaperCodec.decodeRows(module.rows);
      return const [];
    } on FormatException {
      return const [_damaged];
    }
  }

  @override
  List<Finding> findings(RestoreModuleSnapshot module, OrbitData data) => staticFindings(module, data);
}
