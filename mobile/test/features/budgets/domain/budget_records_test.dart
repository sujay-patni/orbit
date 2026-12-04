import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/core/utils/dates.dart';
import 'package:orbit/features/backup/data/data_integrity.dart';
import 'package:orbit/features/backup/data/portable_modules.dart';
import 'package:orbit/features/backup/data/restore_preview.dart';
import 'package:orbit/features/budgets/data/budgets_module.dart';
import 'package:orbit/features/budgets/domain/budget_plan.dart';
import 'package:orbit/features/budgets/domain/budget_records.dart';
import 'package:orbit/shared/ledger/domain/models.dart';

void main() {
  final plan =
      const BudgetPlan.forNewBudget(
        'food:weekly',
        kind: BudgetPeriodKind.weekly,
      ).copyWith(
        alertsOn: true,
        carryUnused: true,
        rolloverFrom: LocalDate(2026, 11, 9),
        weekAmounts: {LocalDate(2026, 11, 9): 120000},
      );
  final mark = BudgetMark(plan.budgetId, LocalDate(2026, 11, 9), 80);
  final records = BudgetRecords(plans: {plan.budgetId: plan}, marks: {mark});
  final rows = BudgetRecordCodec.encode(records);
  const data = OrbitData(
    groups: [],
    accounts: [],
    categories: [],
    txs: [],
    recurring: [],
    currencies: [],
    budgets: [
      Budget(id: 'food:weekly', categoryId: null, amount: 100000, sortOrder: 0),
    ],
  );

  test('plans and marks round trip with colon ids and weekly overrides', () {
    final decoded = BudgetRecordCodec.decode(rows);
    expect(decoded.plans, {plan.budgetId: plan});
    expect(decoded.marks, {mark});
    expect(decoded.budgetIds, {plan.budgetId});
    expect(decoded.plans.clear, throwsUnsupportedError);
    expect(decoded.marks.clear, throwsUnsupportedError);
  });

  test('backup order is stable and input order does not change meaning', () {
    final backup = BudgetRecordCodec.toBackup(rows);
    expect(backup.map((r) => r['recordKey']), rows.keys.toList()..sort());
    expect(
      BudgetRecordCodec.decode(
        BudgetRecordCodec.fromBackup(backup.reversed.toList()),
      ).plans,
      records.plans,
    );
    expect(BudgetRecordCodec.fromBackup(backup), rows);
  });

  final badRows = <String, Map<String, String>>{
    'unknown key': {'future:food': '{}'},
    'bad json': {'plan:food': '{'},
    'plan id mismatch': {'plan:other': BudgetRecordCodec.planJson(plan)},
    'unsupported plan': {'plan:food': '{"v":2}'},
    'unsupported mark': {mark.recordKey: '{"v":2}'},
    'mark has extra fields': {mark.recordKey: '{"v":1,"extra":true}'},
    'mark is not an object': {mark.recordKey: '[]'},
    'bad date': {'mark:food:2026-02-30:80': '{"v":1}'},
    'empty id': {'mark::2026-11-09:80': '{"v":1}'},
    'zero threshold': {'mark:food:2026-11-09:0': '{"v":1}'},
    'negative threshold': {'mark:food:2026-11-09:-1': '{"v":1}'},
    'large threshold': {'mark:food:2026-11-09:1001': '{"v":1}'},
    'noncanonical threshold': {'mark:food:2026-11-09:080': '{"v":1}'},
  };
  for (final c in badRows.entries) {
    test(
      '${c.key} blocks restore rather than silently discarding settings',
      () {
        expect(() => BudgetRecordCodec.decode(c.value), throwsFormatException);
        final backup = [
          for (final e in c.value.entries)
            {
              'recordKey': e.key,
              'value': e.value == '{' ? '{' : jsonDecode(e.value),
            },
        ];
        final snapshot = PortableModules.fromBackup('budgetSettings', backup);
        expect(snapshot.rows, isEmpty);
        expect(snapshot.findings.single.severity, Severity.blocking);
        expect(
          PortableModules.findings(snapshot, data).single.code,
          'budgets_invalid',
        );
      },
    );
  }

  test('duplicate and malformed backup row shapes block restore', () {
    final row = BudgetRecordCodec.toBackup(rows).first;
    for (final input in [
      [row, row],
      [
        <String, dynamic>{'recordKey': 'plan:food'},
      ],
      [
        <String, dynamic>{'recordKey': 1, 'value': <Object?, Object?>{}},
      ],
      [
        <String, dynamic>{...row, 'extra': true},
      ],
    ]) {
      expect(
        BudgetsModule.fromBackup(input).findings.single.severity,
        Severity.blocking,
      );
    }
  });

  test('registration validates against incoming budget ids, including orphan marks', () {
    final snapshot = RestoreModuleSnapshot('budgetSettings', rows);
    expect(PortableModules.findings(snapshot, data), isEmpty);
    final findings = PortableModules.findings(
      snapshot,
      data.copyWith(budgets: []),
    );
    expect(findings.single.code, 'budgets_unknown_budget');
    expect(findings.single.severity, Severity.warning);
    expect(findings.single.count, 1);
    expect(findings.single.sampleIds, [plan.budgetId]);
    final marksOnly = RestoreModuleSnapshot('budgetSettings', {
      mark.recordKey: BudgetRecordCodec.markJson(),
    });
    expect(
      BudgetsModule.staticFindings(
        marksOnly,
        data.copyWith(budgets: []),
      ).single.count,
      1,
    );
  });

  test('an absent section decodes as legacy settings and no fired alerts', () {
    final old = BudgetsModule.fromBackup([]);
    expect(old.findings, isEmpty);
    expect(BudgetRecordCodec.decode(old.rows).plans, isEmpty);
    expect(BudgetRecordCodec.decode(old.rows).marks, isEmpty);
  });
}
