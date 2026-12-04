import 'package:drift/drift.dart' show OrderingTerm;
import 'package:orbit/core/database/orbit_database.dart' show OrbitDatabase, SharedRecordRow;
import 'package:orbit/features/shared_money/data/shared_module.dart';
import 'package:orbit/features/shared_money/domain/shared_model.dart';

class SharedStore {
  SharedStore(this.db);
  final OrbitDatabase db;
  Future<SharedSnapshot> snapshot() async => SharedCodec.decode({
    for (final row in await (db.select(
      db.sharedRecords,
    )..orderBy([(r) => OrderingTerm.asc(r.recordKey)])).get())
      row.recordKey: row.json,
  });

  /// Caller holds the restore boundary and one database transaction.
  Future<void> put(SharedSnapshot snapshot) async {
    final records = SharedCodec.encode(snapshot);
    await db.delete(db.sharedRecords).go();
    await db.batch(
      (b) => b.insertAll(db.sharedRecords, [
        for (final e in records.entries) SharedRecordRow(recordKey: e.key, json: e.value).toCompanion(false),
      ]),
    );
  }
}
