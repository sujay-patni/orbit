import 'dart:convert';

import 'package:orbit/app/orbit_runtime.dart';
import 'package:orbit/core/database/orbit_database.dart' show CategorisationRuleRow;
import 'package:orbit/core/database/system_categories.dart';
import 'package:orbit/core/utils/checked_math.dart';
import 'package:orbit/core/utils/preconditions.dart';
import 'package:orbit/features/rules/data/rules_module.dart';
import 'package:orbit/features/rules/domain/categorisation_rule.dart';
import 'package:orbit/features/rules/domain/rules_repository.dart';

/// RoomRulesRepository port: dataset-scoped, exact observed-set reordering, no ledger writes.
class RuleStore implements RulesRepository {
  RuleStore(this.runtime, {required this.expectedDatasetGeneration});
  final OrbitRuntime runtime;
  final int expectedDatasetGeneration;

  List<CategorisationRule> _decode(List<CategorisationRuleRow> rows) =>
      RuleCodec.decodeRows({for (final row in rows) row.id: row.ruleJson});

  @override
  Stream<List<CategorisationRule>> get rules => runtime.db.select(runtime.db.categorisationRules).watch().map(_decode);

  Future<List<CategorisationRule>> _all() async =>
      _decode(await runtime.db.select(runtime.db.categorisationRules).get());
  Future<T> _mutate<T>(Future<T> Function() action) => runtime.boundary.mutate(
    () => runtime.db.transaction(() async {
      require(
        runtime.datasetGeneration.value == expectedDatasetGeneration,
        'Data was replaced. Reopen rules before making changes.',
      );
      return action();
    }),
  );
  Future<void> _upsert(CategorisationRule rule) => runtime.db
      .into(runtime.db.categorisationRules)
      .insertOnConflictUpdate(
        CategorisationRuleRow(
          id: rule.id,
          ruleJson: jsonEncode(RuleCodec.encode(rule)),
        ).toCompanion(false),
      )
      .then((_) {});

  @override
  Future<CategorisationRule> save(
    CategorisationRule rule,
    int? expectedRevision,
  ) => _mutate(() async {
    final existing = await _all();
    final original = existing.where((r) => r.id == rule.id).firstOrNull;
    require(
      expectedRevision == null ? original == null : original?.revision == expectedRevision,
      'Rules changed. Reload before saving.',
    );
    require(
      !existing.any(
        (r) => r.id != rule.id && r.name.toLowerCase() == rule.name.toLowerCase(),
      ),
      'A rule with this name already exists.',
    );
    var position = original?.position ?? 0;
    if (original == null && existing.isNotEmpty) {
      final maximum = existing.map((r) => r.position).reduce((a, b) => a > b ? a : b);
      if (maximum == 0x7fffffff) throw OverflowError();
      position = maximum + 1;
    }
    final saved = rule.copyWith(
      position: position,
      revision: original == null ? 1 : addExact(original.revision, 1),
    );
    RuleValidation.validate(saved);
    final db = runtime.db;
    final accounts = await db.select(db.accounts).get();
    final categories = await db.select(db.categories).get();
    final tags = await db.select(db.tags).get();
    final targets = RuleTargets(
      accounts: {
        for (final a in accounts)
          a.id: RuleAccount(
            a.currency,
            available: a.deleted == 0 && a.hidden == 0,
          ),
      },
      categories: {
        for (final c in categories)
          c.id: RuleCategory(c.type, available: c.archived == 0 && !SystemCategories.contains(c.id)),
      },
      tags: {for (final t in tags) t.id},
    );
    final issues = !saved.enabled
        ? <String>[]
        : RuleValidation.targetIssues(
            saved,
            RuleInput(
              type: saved.conditions.type,
              note: '',
              currency: saved.conditions.amount?.currency ?? targets.accounts[saved.actions.accountId]?.currency,
            ),
            targets,
          );
    require(issues.isEmpty, issues.join(' '));
    await _upsert(saved);
    return saved;
  });

  @override
  Future<void> delete(String id, int expectedRevision) => _mutate(() async {
    require(
      (await _all()).where((r) => r.id == id).firstOrNull?.revision == expectedRevision,
      'Rules changed. Reload before deleting.',
    );
    await (runtime.db.delete(
      runtime.db.categorisationRules,
    )..where((r) => r.id.equals(id))).go();
  });

  @override
  Future<void> reorder(List<String> ids, Map<String, int> expectedRevisions) => _mutate(() async {
    final current = {for (final r in await _all()) r.id: r};
    require(
      ids.length == ids.toSet().length &&
          ids.toSet().containsAll(current.keys) &&
          current.length == ids.length &&
          expectedRevisions.length == current.length &&
          current.values.every(
            (r) => expectedRevisions[r.id] == r.revision,
          ),
      'Rules changed. Reload before reordering.',
    );
    for (final (position, id) in ids.indexed) {
      final rule = current[id]!;
      if (rule.position != position) {
        await _upsert(
          rule.copyWith(
            position: position,
            revision: addExact(rule.revision, 1),
          ),
        );
      }
    }
  });
}
