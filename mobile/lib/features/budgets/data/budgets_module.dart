import 'package:orbit/core/database/orbit_database.dart' hide Recurring, RestoreReceipt;
import 'package:orbit/features/backup/backup.dart'
    show Finding, RestoreModuleRegistration, RestoreModuleSnapshot, Severity;
import 'package:orbit/features/budgets/domain/budget_records.dart';
import 'package:orbit/shared/ledger/domain/models.dart';

/// `budget_records` as a backup / restore module (PLAN 5.1, A2). A backup without this section restores
/// as "no settings": every budget behaves as before 0.5.
class BudgetsModule implements RestoreModuleRegistration {
  BudgetsModule(this.db);
  final OrbitDatabase db;
  static const moduleName = BudgetRecordCodec.name;

  @override
  String get name => moduleName;

  @override
  Future<RestoreModuleSnapshot> capture() async {
    final rows = {
      for (final r in await db.select(db.budgetRecords).get()) r.recordKey: r.json,
    };
    BudgetRecordCodec.decode(rows);
    return RestoreModuleSnapshot(moduleName, rows);
  }

  @override
  Future<void> replace(Map<String, String> rows) async {
    BudgetRecordCodec.decode(rows);
    await db.delete(db.budgetRecords).go();
    await db.batch(
      (b) => b.insertAll(db.budgetRecords, [
        for (final e in rows.entries) BudgetRecordRow(recordKey: e.key, json: e.value),
      ]),
    );
  }

  @override
  Future<Map<String, List<Map<String, dynamic>>>> backupRows() async => {
    moduleName: BudgetRecordCodec.toBackup((await capture()).rows),
  };

  /// A damaged section blocks the restore; it never becomes an empty, successful one.
  static RestoreModuleSnapshot fromBackup(List<Map<String, dynamic>> records) {
    try {
      return RestoreModuleSnapshot(
        moduleName,
        BudgetRecordCodec.fromBackup(records),
      );
    } catch (_) {
      return const RestoreModuleSnapshot(moduleName, {}, findings: [_invalid]);
    }
  }

  static const _invalid = Finding(
    'budgets_invalid',
    Severity.blocking,
    moduleName,
    "The backup's budget settings are damaged or unsupported. Restore was blocked.",
    1,
    [],
  );

  @override
  List<Finding> findings(RestoreModuleSnapshot module, OrbitData data) => staticFindings(module, data);

  /// Records for a budget the incoming ledger does not have are kept but ignored: a warning, not a block.
  static List<Finding> staticFindings(
    RestoreModuleSnapshot module,
    OrbitData data,
  ) {
    if (module.findings.isNotEmpty) return module.findings;
    try {
      final known = {for (final b in data.budgets) b.id};
      final stale = BudgetRecordCodec.decode(
        module.rows,
      ).budgetIds.where((id) => !known.contains(id)).toList()..sort();
      if (stale.isEmpty) return const [];
      return [
        Finding(
          'budgets_unknown_budget',
          Severity.warning,
          moduleName,
          '${stale.length} budget setting(s) belong to a budget that is not in this backup. They will be ignored.',
          stale.length,
          stale.take(5).toList(),
        ),
      ];
    } catch (_) {
      return const [_invalid];
    }
  }
}
