import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:orbit/core/database/orbit_dao.dart';
import 'package:orbit/core/database/orbit_database.dart' show OrbitDatabase, TradingRecordRow;
import 'package:orbit/features/backup/backup.dart'
    show Finding, RestoreModuleRegistration, RestoreModuleSnapshot, Severity;
import 'package:orbit/features/trading/data/trading_records.dart';
import 'package:orbit/features/trading/domain/trading_model.dart';
import 'package:orbit/shared/ledger/domain/models.dart';

class TradingModule implements RestoreModuleRegistration {
  TradingModule(this.db);
  final OrbitDatabase db;
  static const moduleName = TradingCodec.moduleName;
  @override
  String get name => moduleName;
  static Future<Map<String, String>> readRows(OrbitDatabase db) async => {
    for (final r in await (db.select(db.tradingRecords)..orderBy([(t) => OrderingTerm.asc(t.recordKey)])).get())
      r.recordKey: r.json,
  };
  static Future<TradingSnapshot> read(OrbitDatabase db) async => TradingCodec.decodeRows(await readRows(db));
  static Future<void> write(OrbitDatabase db, TradingSnapshot snapshot) async {
    for (final record in snapshot.records) {
      await db
          .into(db.tradingRecords)
          .insertOnConflictUpdate(
            TradingRecordRow(recordKey: record.key, json: TradingCodec.encode(record)).toCompanion(false),
          );
    }
  }

  @override
  Future<RestoreModuleSnapshot> capture() async {
    final rows = await readRows(db);
    try {
      TradingRecords.validate(
        TradingCodec.decodeRows(rows),
        await OrbitDao(db).snapshot(),
        trash: await OrbitDao(db).allTrash(),
      );
      return RestoreModuleSnapshot(name, rows);
    } on FormatException {
      return RestoreModuleSnapshot(name, rows, findings: const [_damaged]);
    }
  }

  @override
  Future<void> replace(Map<String, String> rows) async {
    final snapshot = TradingCodec.decodeRows(rows);
    TradingRecords.validate(snapshot, await OrbitDao(db).snapshot());
    await db.delete(db.tradingRecords).go();
    await write(db, snapshot);
  }

  @override
  Future<Map<String, List<Map<String, dynamic>>>> backupRows() async {
    final snapshot = await capture();
    if (snapshot.findings.isNotEmpty) throw StateError('Trading records need review before backup.');
    return {
      name: [for (final json in snapshot.rows.values) jsonDecode(json) as Map<String, dynamic>],
    };
  }

  static RestoreModuleSnapshot fromBackup(List<Map<String, dynamic>> rows) {
    try {
      final snapshot = TradingCodec.build(rows.map(TradingCodec.fromJson));
      return RestoreModuleSnapshot(moduleName, {for (final r in snapshot.records) r.key: TradingCodec.encode(r)});
    } on FormatException {
      return const RestoreModuleSnapshot(moduleName, {}, findings: [_damaged]);
    }
  }

  static const _damaged = Finding(
    'trading_integrity',
    Severity.blocking,
    moduleName,
    'Trading records or their entries are damaged. Restore was not started.',
    1,
    [],
  );
  static List<Finding> staticFindings(RestoreModuleSnapshot module, OrbitData data) {
    if (module.findings.isNotEmpty) return module.findings;
    try {
      TradingRecords.validate(TradingCodec.decodeRows(module.rows), data);
      return const [];
    } on FormatException {
      return const [_damaged];
    }
  }

  @override
  List<Finding> findings(RestoreModuleSnapshot module, OrbitData data) => staticFindings(module, data);
}

/// Called only inside an existing checked boundary/transaction; never writes money or bin rows.
Future<void> cleanupDeletedTrading(OrbitDatabase db, int now) async {
  final snapshot = await TradingModule.read(db);
  final bin = {for (final t in await OrbitDao(db).allTrash()) t.id};
  final live = {for (final t in (await OrbitDao(db).snapshot()).txs) t.id};
  final cutoff = now - 30 * 24 * 60 * 60 * 1000;
  final stale = [
    for (final r in snapshot.deletedFills)
      if (r.ownedTxIds.isEmpty
          ? r.deletedAt! <= cutoff
          : (!r.ownedTxIds.any(bin.contains) && !r.ownedTxIds.any(live.contains)))
        r.key,
  ];
  if (stale.isNotEmpty) await (db.delete(db.tradingRecords)..where((t) => t.recordKey.isIn(stale))).go();
}
