// F3 budget settings record, synthetic data only.
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/core/utils/dates.dart';
import 'package:orbit/features/budgets/domain/budget_plan.dart';

void main() {
  final full = BudgetPlan(
    budgetId: 'b:1',
    kind: BudgetPeriodKind.weekly,
    monthStartDay: 25,
    weekStartDay: sunday,
    basis: BudgetBasis.ledger,
    carryUnused: true,
    carryOverspend: true,
    rolloverFrom: LocalDate(2026, 9, 1),
    alertsOn: true,
    thresholds: const [50, 100],
    notify: true,
    weekAmounts: {LocalDate(2026, 10, 11): 150000, LocalDate(2026, 10, 4): 0},
  );

  test('JSON round trip, through text', () {
    for (final p in [
      full,
      const BudgetPlan(budgetId: 'x'),
      const BudgetPlan.legacy('y'),
      const BudgetPlan.forNewBudget('z'),
    ]) {
      expect(BudgetPlan.fromJson(jsonDecode(jsonEncode(p.toJson()))), p);
    }
  });

  test('defaults match the approved plan', () {
    const legacy = BudgetPlan.legacy('a');
    expect(
      (legacy.basis, legacy.monthStartDay, legacy.alertsOn, legacy.rollover),
      (BudgetBasis.ledger, null, false, false),
    );
    const fresh = BudgetPlan.forNewBudget('a');
    expect(
      (fresh.basis, fresh.monthStartDay, fresh.alertsOn, fresh.notify),
      (BudgetBasis.personalShare, 1, false, false),
    );
    expect(fresh.thresholds, [80, 100]);
  });

  test('thresholds come back sorted', () {
    final json = full.toJson()..['thresholds'] = [100, 80];
    expect(BudgetPlan.fromJson(json).thresholds, [80, 100]);
  });

  test('damaged records are refused', () {
    Map<String, Object?> with_(String k, Object? v) => full.toJson()..[k] = v;
    final bad = <Object?>[
      null,
      'text',
      with_('v', 2),
      with_('budgetId', ''),
      with_('kind', 'daily'),
      with_('basis', 'guess'),
      with_('monthStartDay', 0),
      with_('monthStartDay', 32),
      with_('weekStartDay', 8),
      with_('thresholds', [0]),
      with_('thresholds', [80, 80]),
      with_('thresholds', ['80']),
      with_('carryUnused', 'yes'),
      with_('weekAmounts', {'2026-02-30': 1}),
      with_('weekAmounts', {'2026-10-05': -1}),
      with_('rolloverFrom', 20260901),
      full.toJson()..remove('notify'),
    ];
    for (final b in bad) {
      expect(() => BudgetPlan.fromJson(b), throwsFormatException, reason: '$b');
    }
  });

  test('record keys; mark keys parse back even with ":" in the budget id', () {
    expect(BudgetRecordKeys.plan('b:1'), 'plan:b:1');
    final m = BudgetMark('b:1', LocalDate(2026, 10, 1), 80);
    expect(m.recordKey, 'mark:b:1:2026-10-01:80');
    expect(BudgetRecordKeys.parseMark(m.recordKey), m);
    expect(m.recordKey.startsWith(BudgetRecordKeys.markPrefix('b:1')), isTrue);
    for (final bad in [
      'plan:b',
      'mark:b',
      'mark:b:2026-10-01',
      'mark:b:2026-13-01:80',
      'mark::2026-10-01:80',
      'mark:b:2026-10-01:x',
    ]) {
      expect(BudgetRecordKeys.parseMark(bad), isNull, reason: bad);
    }
  });
}
