import 'package:flutter/material.dart';
import 'package:orbit/core/design_system/charts.dart';
import 'package:orbit/core/design_system/components.dart';
import 'package:orbit/core/design_system/page_frame.dart';
import 'package:orbit/core/theme/theme.dart';
import 'package:orbit/core/utils/dates.dart';
import 'package:orbit/features/budgets/data/budget_engine.dart';
import 'package:orbit/features/budgets/domain/budget_plan.dart';
import 'package:orbit/features/budgets/presentation/budget_data.dart';
import 'package:orbit/features/budgets/presentation/budget_setup_screen.dart' show monthName;
import 'package:orbit/shared/ledger/domain/ledger_view.dart';
import 'package:orbit/shared/ledger/domain/money.dart';
import 'package:orbit/shared/ledger/domain/periods.dart';

/// "Oct 2026" for a calendar month, else "25 Sep – 24 Oct 2026".
String periodLabel(Period p) {
  final last = p.endInclusive;
  if (p.start.day == 1 && p.endExclusive.day == 1 && YearMonth.from(p.start) == YearMonth.from(last)) {
    return monthName(YearMonth.from(p.start));
  }
  String short(LocalDate d) => '${d.day} ${monthName(YearMonth.from(d)).split(' ').first}';
  return '${short(p.start)} – ${short(last)} ${last.year}';
}

/// Past periods of one budget (PLAN 2.8): limit (with carry), used, over / under, and a limit-vs-used chart.
class BudgetHistoryScreen extends StatelessWidget {
  const BudgetHistoryScreen({super.key, required this.id, this.today});
  final String id;
  final LocalDate? today;

  @override
  Widget build(BuildContext context) => BudgetDataBuilder(
    builder: (context, ledger, data) {
      final engine = data is BudgetDataReady ? data.engine : null;
      final budget = engine?.budget(id);
      if (engine != null && budget == null) return _gone(context, ledger.loaded);
      final title = budget == null
          ? 'Budget history'
          : budget.categoryId == null
          ? LedgerView.totalBudget
          : ledger.categoryLabel(budget.categoryId);
      return PageFrame(
        route: 'budgetHistory/$id',
        child: Column(
          children: [
            OrbitTopBar(title: '$title · History', back: true),
            Expanded(
              child: switch (data) {
                BudgetDataLoading() => const EmptyNote('Loading history…'),
                BudgetDataUnavailable(:final reason) => EmptyNote(reason),
                BudgetDataReady() => _list(context, ledger, engine!.history(budget!, today ?? LocalDate.today())),
              },
            ),
          ],
        ),
      );
    },
  );

  Widget _gone(BuildContext context, bool loaded) {
    if (loaded) {
      final route = ModalRoute.of(context);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (context.mounted && route?.isCurrent == true) Navigator.of(context).maybePop();
      });
    }
    return const SizedBox.shrink();
  }

  Widget _list(BuildContext context, LedgerView ledger, List<BudgetSummary> rows) {
    String shown(int v) => AmountPrivacy.of(context).show(money(v, ledger.mainCurrency));
    final charted = [
      for (final r in rows.take(6).toList().reversed)
        if (r.used != null) (periodLabel(r.period).split(' ').first, r.limit, r.used!),
    ];
    return ListView(
      key: PageStorageKey('budget-history-$id'),
      padding: const EdgeInsets.symmetric(vertical: 12),
      children: [
        if (charted.isNotEmpty) ...[
          IncomeExpenseBars(points: charted, currency: ledger.mainCurrency),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
            child: Text('Green: limit · Red: used', style: OrbitText.dim(context, OrbitText.caption)),
          ),
        ],
        for (final r in rows) ...[
          ListTile(
            key: ValueKey('history-${r.periodKey}'),
            onTap: r.kind == BudgetPeriodKind.weekly
                ? () => OrbitShell.of(context).nav.push<void>(r.detailRoute)
                : null,
            title: Text(periodLabel(r.period), style: OrbitText.on(context, OrbitText.row)),
            subtitle: Text(
              r.carried == 0
                  ? 'Limit ${shown(r.limit)}'
                  : 'Limit ${shown(r.limit)} (carried ${r.carried > 0 ? '+' : '−'}${shown(r.carried.abs())})',
              style: OrbitText.dim(context, OrbitText.rowSecondary),
            ),
            trailing: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.end,
              children: r.used == null
                  ? [Text('Unavailable', style: OrbitText.dim(context, OrbitText.rowSecondary))]
                  : [
                      Text('Used ${shown(r.used!)}', style: OrbitText.on(context, OrbitText.amount)),
                      Text(
                        r.over! > 0 ? 'Over ${shown(r.over!)}' : 'Under ${shown(r.remaining!)}',
                        style: OrbitText.rowSecondary.copyWith(
                          color: r.over! > 0
                              ? Theme.of(context).colorScheme.error
                              : Theme.of(context).colorScheme.primary,
                        ),
                      ),
                    ],
            ),
          ),
          Divider(height: 1, thickness: 1, color: Theme.of(context).colorScheme.outlineVariant),
        ],
      ],
    );
  }
}
