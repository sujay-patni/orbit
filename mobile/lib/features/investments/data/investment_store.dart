import 'package:drift/drift.dart';
import 'package:orbit/core/database/orbit_database.dart';
import 'package:orbit/features/investments/data/investments_module.dart';
import 'package:orbit/features/investments/domain/investment_model.dart';

/// Room InvestmentDao equivalent. Writes run inside the caller's boundary/transaction.
class InvestmentStore {
  InvestmentStore(this.db);
  final OrbitDatabase db;

  SimpleSelectStatement<InvestmentRecords, InvestmentRecordRow> _ordered() =>
      db.select(db.investmentRecords)..orderBy([(t) => OrderingTerm.asc(t.recordKey)]);
  Future<List<InvestmentRecordRow>> all() => _ordered().get();
  Stream<List<InvestmentRecordRow>> observe() => _ordered().watch();
  Future<InvestmentSnapshot> snapshot() async => decode(await all());
  static InvestmentSnapshot decode(List<InvestmentRecordRow> rows) =>
      InvestmentCodec.decode({for (final r in rows) r.recordKey: r.json});

  Future<void> upsert(List<InvestmentRecordRow> rows) => db.batch(
    (b) => b.insertAllOnConflictUpdate(
      db.investmentRecords,
      rows.map((r) => r.toCompanion(false)),
    ),
  );
  Future<void> delete(List<String> keys) => (db.delete(
    db.investmentRecords,
  )..where((t) => t.recordKey.isIn(keys))).go();
  Future<void> clear() => db.delete(db.investmentRecords).go();
  Future<void> save(InvestmentSnapshot snapshot) async {
    final rows = InvestmentCodec.encode(snapshot);
    final stale = (await all()).map((r) => r.recordKey).where((k) => !rows.containsKey(k)).toList();
    if (stale.isNotEmpty) await delete(stale);
    await upsert([
      for (final e in rows.entries) InvestmentRecordRow(recordKey: e.key, json: e.value),
    ]);
  }
}
