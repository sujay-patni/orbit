import 'dart:convert';

import 'package:drift/drift.dart' show OrderingTerm;
import 'package:orbit/core/database/orbit_dao.dart';
import 'package:orbit/core/database/orbit_database.dart' hide Recurring, RestoreReceipt;
import 'package:orbit/features/backup/backup.dart'
    show Finding, RestoreModuleRegistration, RestoreModuleSnapshot, Severity;
import 'package:orbit/features/shared_money/data/shared_module.dart';
import 'package:orbit/features/shared_money/domain/shared_engine.dart';
import 'package:orbit/features/shared_money/domain/sources/sources_codec.dart';
import 'package:orbit/features/shared_money/domain/sources/sources_engine.dart';
import 'package:orbit/features/shared_money/domain/sources/sources_model.dart';
import 'package:orbit/shared/ledger/domain/models.dart';

/// Reads and replaces `shared_source_records`. The caller holds the restore boundary and one transaction.
class SourcesStore {
  SourcesStore(this.db);
  final OrbitDatabase db;

  Future<Map<String, String>> rows() async => {
    for (final r in await (db.select(db.sharedSourceRecords)..orderBy([(r) => OrderingTerm.asc(r.recordKey)])).get())
      r.recordKey: r.json,
  };

  Future<SourcesSnapshot> snapshot() async => SourcesCodec.decodeStored(await rows());

  Future<void> put(SourcesSnapshot snapshot) => replaceRows(SourcesCodec.encode(snapshot));

  Future<void> replaceRows(Map<String, String> rows) async {
    await db.delete(db.sharedSourceRecords).go();
    await db.batch(
      (b) => b.insertAll(db.sharedSourceRecords, [
        for (final e in rows.entries) SharedSourceRecordRow(recordKey: e.key, json: e.value),
      ]),
    );
  }
}

/// The whole check a stored or incoming sources section must pass: strict decode, then the engine's rules against the
/// ledger beside it. Entries the 0.4 People records own can never also belong to a source bill (D7).
void validateSources(SourcesSnapshot s, OrbitData ledger, {SharedSnapshotRows shared = const {}}) {
  final owned = shared.isEmpty ? const <String>{} : SharedEngine.ownedTxIds(SharedCodec.decode(shared));
  SourcesEngine.validate(s, ledger, unavailable: owned);
}

typedef SharedSnapshotRows = Map<String, String>;

/// `sharedSources` backup / restore module (PLAN §5.5). A backup without it restores as "no sources yet".
class SourcesModule implements RestoreModuleRegistration {
  SourcesModule(this.db, {Future<OrbitData> Function()? ledger}) : _ledger = ledger ?? OrbitDao(db).snapshot;
  final OrbitDatabase db;
  final Future<OrbitData> Function() _ledger;

  @override
  String get name => SourcesCodec.name;

  Future<SharedSnapshotRows> _sharedRows() async => {
    for (final r in await db.select(db.sharedRecords).get()) r.recordKey: r.json,
  };

  /// Always the current record format: older stored rows (0.5 people with an app, identity links) are written as
  /// decoded, so a backup never carries them forward (PLAN §18.4).
  @override
  Future<RestoreModuleSnapshot> capture() async {
    final snapshot = await SourcesStore(db).snapshot();
    validateSources(snapshot, await _ledger(), shared: await _sharedRows());
    return RestoreModuleSnapshot(name, SourcesCodec.encode(snapshot));
  }

  /// Runs after the core ledger and `sharedExpenses` are in place (restore order: after sharedExpenses). Older rows
  /// are stored upgraded (people made global, identity links merged).
  @override
  Future<void> replace(Map<String, String> rows) async {
    final snapshot = SourcesCodec.decode(rows);
    validateSources(snapshot, await _ledger(), shared: await _sharedRows());
    await SourcesStore(db).put(snapshot);
  }

  @override
  List<Finding> findings(RestoreModuleSnapshot module, OrbitData data) => staticFindings(module, data);

  @override
  Future<Map<String, List<Map<String, dynamic>>>> backupRows() async => {
    name: [for (final v in (await capture()).rows.values) jsonDecode(v) as Map<String, dynamic>],
  };

  /// Structural decode only; [staticFindings] checks the rows against the ledger they will sit beside.
  static RestoreModuleSnapshot fromBackup(List<Map<String, dynamic>> records) {
    try {
      final rows = {for (final o in records) SourcesCodec.key(o): jsonEncode(o)};
      if (rows.length != records.length) throw const FormatException('Duplicate shared-source records.');
      SourcesCodec.decode(rows);
      return RestoreModuleSnapshot(SourcesCodec.name, rows);
    } catch (_) {
      return _damaged;
    }
  }

  /// Blocking when the rows are damaged or point at entries / accounts missing from the incoming [data].
  /// (The D7 cross-check with the incoming 0.4 records runs again in [replace], inside the restore transaction.)
  static List<Finding> staticFindings(RestoreModuleSnapshot module, OrbitData data) {
    if (module.findings.isNotEmpty) return module.findings;
    try {
      validateSources(SourcesCodec.decode(module.rows), data);
      return const [];
    } catch (_) {
      return _damaged.findings;
    }
  }

  static const _damaged = RestoreModuleSnapshot(
    SourcesCodec.name,
    {},
    findings: [
      Finding(
        'shared_sources_integrity',
        Severity.blocking,
        SourcesCodec.name,
        'The shared bills section (Splitwise, Splitkaro, Borrow) is damaged or does not match the incoming ledger.',
        1,
        [],
      ),
    ],
  );
}
