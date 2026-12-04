import 'package:orbit/app/orbit_runtime.dart';
import 'package:orbit/core/database/orbit_database.dart' show BudgetRecordRow, OrbitDatabase;
import 'package:orbit/core/utils/preconditions.dart';
import 'package:orbit/features/budgets/domain/budget_plan.dart';
import 'package:orbit/features/budgets/domain/budget_records.dart';

/// F3's own rows in `budget_records` (PLAN 5.5, rulings 3): every write runs inside `boundary.mutate`, one
/// `db.transaction` and the dataset generation check, as goals and rules do. Never writes ledger rows.
///
/// Saving a new budget together with its settings, and deleting a budget with its records, go through
/// F10's `store.atomic` once slice A lands. Callers must not split either operation into separate
/// core-budget and record writes. This store only changes records of existing budgets.
class BudgetStore {
  BudgetStore(this.runtime, {required this.expectedDatasetGeneration});
  final OrbitRuntime runtime;
  final int expectedDatasetGeneration;

  OrbitDatabase get _db => runtime.db;

  static BudgetRecords decode(List<BudgetRecordRow> rows) =>
      BudgetRecordCodec.decode({for (final r in rows) r.recordKey: r.json});

  static Stream<BudgetRecords> observe(OrbitDatabase db) => db.select(db.budgetRecords).watch().map(decode);
  static Future<BudgetRecords> load(OrbitDatabase db) async => decode(await db.select(db.budgetRecords).get());

  /// Writes [plan]'s row in the transaction that is already open: only from inside an F10 `store.atomic`
  /// block that saves the core budget too, so both commit or neither does (saving.md item 1).
  static Future<void> putPlanInTransaction(OrbitDatabase db, BudgetPlan plan) async {
    BudgetPlan.fromJson(plan.toJson());
    await db
        .into(db.budgetRecords)
        .insertOnConflictUpdate(
          BudgetRecordRow(
            recordKey: BudgetRecordKeys.plan(plan.budgetId),
            json: BudgetRecordCodec.planJson(plan),
          ),
        );
  }

  /// Removes [budgetId]'s settings and fired alerts in the transaction that is already open: only from inside
  /// the F10 `store.atomic` block that deletes the core budget (PLAN 5.5).
  static Future<void> removeInTransaction(OrbitDatabase db, String budgetId) async {
    final plan = BudgetRecordKeys.plan(budgetId), prefix = BudgetRecordKeys.markPrefix(budgetId);
    final keys = [
      for (final r in await db.select(db.budgetRecords).get())
        if (r.recordKey == plan ||
            (r.recordKey.startsWith(prefix) && BudgetRecordKeys.parseMark(r.recordKey)?.budgetId == budgetId))
          r.recordKey,
    ];
    if (keys.isNotEmpty) await (db.delete(db.budgetRecords)..where((t) => t.recordKey.isIn(keys))).go();
  }

  Future<T> _mutate<T>(Future<T> Function() action) => runtime.boundary.mutate(
    () => _db.transaction(() async {
      require(
        runtime.startup.value is StartupReady,
        'Data is not ready. Reopen budgets when recovery finishes.',
      );
      require(
        runtime.datasetGeneration.value == expectedDatasetGeneration,
        'Data was replaced. Reopen budgets before making changes.',
      );
      return action();
    }),
  );

  Future<Set<String>> _budgetIds() async => {
    for (final b in await _db.select(_db.budgets).get()) b.id,
  };

  /// Saves the settings of an existing budget.
  Future<void> savePlan(BudgetPlan plan) => _mutate(() async {
    require(
      (await _budgetIds()).contains(plan.budgetId),
      'This budget no longer exists.',
    );
    BudgetPlan.fromJson(plan.toJson());
    await _db
        .into(_db.budgetRecords)
        .insertOnConflictUpdate(
          BudgetRecordRow(
            recordKey: BudgetRecordKeys.plan(plan.budgetId),
            json: BudgetRecordCodec.planJson(plan),
          ),
        );
  });

  /// Claims fired alerts once. Only returned marks were newly written and may be delivered; a
  /// second check queued behind this one must not deliver the same threshold again.
  Future<Set<BudgetMark>> addMarks(Iterable<BudgetMark> marks) => _mutate(
    () async {
      final records = {
        for (final m in marks) m.recordKey: BudgetRecordCodec.markJson(),
      };
      final validated = BudgetRecordCodec.decode(records);
      final ids = await _budgetIds();
      final existing = {
        for (final row in await _db.select(_db.budgetRecords).get()) row.recordKey,
      };
      final added = {
        for (final mark in validated.marks)
          if (ids.contains(mark.budgetId) && !existing.contains(mark.recordKey)) mark,
      };
      final rows = [
        for (final m in added)
          BudgetRecordRow(
            recordKey: m.recordKey,
            json: BudgetRecordCodec.markJson(),
          ),
      ];
      if (rows.isEmpty) return const <BudgetMark>{};
      await _db.batch((b) => b.insertAll(_db.budgetRecords, rows));
      return Set.unmodifiable(added);
    },
  );

  /// Clears only the settings and alerts. Budget deletion must instead remove both kinds of rows
  /// inside F10's atomic block; this method must not be called as a second write after deletion.
  Future<void> removeFor(String budgetId) => _mutate(() => removeInTransaction(_db, budgetId));
}
