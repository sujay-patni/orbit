import 'dart:convert';

import 'package:orbit/features/budgets/domain/budget_plan.dart';

/// Everything in `budget_records`, decoded: settings by budget id and fired alerts.
class BudgetRecords {
  const BudgetRecords({this.plans = const {}, this.marks = const {}});
  static const empty = BudgetRecords();

  final Map<String, BudgetPlan> plans;
  final Set<BudgetMark> marks;

  /// Budget ids that records point to (for the "unknown budget" restore finding).
  Set<String> get budgetIds => {
    ...plans.keys,
    for (final m in marks) m.budgetId,
  };
}

/// Strict codec for `budget_records` rows and the `budgets` backup section. Anything unexpected throws
/// [FormatException]; nothing is dropped silently.
abstract final class BudgetRecordCodec {
  /// Backup section name (R1 ruling 25: never a core table name such as `budgets`; PLAN section 6 row 3).
  static const name = 'budgetSettings';
  static const _markJson = {'v': 1};

  static BudgetRecords decode(Map<String, String> rows) {
    final plans = <String, BudgetPlan>{};
    final marks = <BudgetMark>{};
    for (final e in rows.entries) {
      final value = jsonDecode(e.value);
      if (e.key.startsWith('plan:')) {
        final plan = BudgetPlan.fromJson(value);
        if (BudgetRecordKeys.plan(plan.budgetId) != e.key) {
          throw const FormatException('Budget settings key mismatch.');
        }
        plans[plan.budgetId] = plan;
      } else {
        final mark = BudgetRecordKeys.parseMark(e.key);
        if (mark == null || mark.recordKey != e.key) {
          throw FormatException('Unknown budget record "${e.key}".');
        }
        if (value is! Map || value.length != 1 || value['v'] != 1) {
          throw const FormatException('Bad budget alert record.');
        }
        marks.add(mark);
      }
    }
    return BudgetRecords(
      plans: Map.unmodifiable(plans),
      marks: Set.unmodifiable(marks),
    );
  }

  static Map<String, String> encode(BudgetRecords records) => {
    for (final p in records.plans.values) BudgetRecordKeys.plan(p.budgetId): jsonEncode(p.toJson()),
    for (final m in records.marks) m.recordKey: jsonEncode(_markJson),
  };

  static String planJson(BudgetPlan p) => jsonEncode(p.toJson());
  static String markJson() => jsonEncode(_markJson);

  /// Backup rows: `{"recordKey": ..., "value": {...}}`, sorted by key so backups are stable.
  static List<Map<String, dynamic>> toBackup(Map<String, String> rows) => [
    for (final k in (rows.keys.toList()..sort())) {'recordKey': k, 'value': jsonDecode(rows[k]!)},
  ];

  static Map<String, String> fromBackup(List<Map<String, dynamic>> records) {
    final rows = <String, String>{};
    for (final r in records) {
      final key = r['recordKey'];
      if (r.length != 2 || key is! String || !r.containsKey('value')) {
        throw const FormatException('Bad budgets backup row.');
      }
      if (rows.containsKey(key)) {
        throw const FormatException('Duplicate budgets backup row.');
      }
      rows[key] = jsonEncode(r['value']);
    }
    decode(rows);
    return rows;
  }
}
