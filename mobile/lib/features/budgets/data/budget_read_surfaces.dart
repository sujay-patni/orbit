import 'package:orbit/core/utils/dates.dart';
import 'package:orbit/features/budgets/data/budget_engine.dart';
import 'package:orbit/features/budgets/domain/budget_plan.dart';
import 'package:orbit/shared/ledger/domain/ledger_view.dart';
import 'package:orbit/shared/ledger/domain/periods.dart';

/// Every evaluated period overlapping the selected app month, kept separate. Derived monthly totals
/// come only from the engine's compatible-group projection; no sums of different periods or bases.
List<BudgetSummary> totalBudgetSummaries(
  BudgetEngine engine,
  YearMonth month,
  LocalDate today,
) {
  final rows = engine.summariesOverlapping(
    monthPeriod(month, engine.inputs.view.settings),
    today,
  );
  final overall = rows.where((r) => r.isOverall).toList();
  final implied = <BudgetSummary>[];
  if (overall.isEmpty) {
    final keys = {
      for (final r in rows)
        if (r.kind == BudgetPeriodKind.monthly) r.periodKey,
    };
    for (final key in keys) {
      final detail = engine.detailForKey(LedgerView.impliedTotal, key, today);
      if (detail != null) implied.add(detail.summary);
    }
  }
  return List.unmodifiable([
    ...overall,
    ...implied,
    ...rows.where((r) => !r.isOverall),
  ]);
}
