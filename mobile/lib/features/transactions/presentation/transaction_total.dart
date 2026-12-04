import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:orbit/core/design_system/charts.dart';
import 'package:orbit/core/design_system/page_frame.dart';
import 'package:orbit/core/theme/theme.dart';
import 'package:orbit/core/utils/dates.dart';
import 'package:orbit/features/backup/backup.dart' show transactionsCsv;
import 'package:orbit/features/budgets/budgets.dart'
    show
        BudgetBasis,
        BudgetDataBuilder,
        BudgetDataLoading,
        BudgetDataReady,
        BudgetDataUnavailable,
        BudgetPeriodKind,
        BudgetStatus,
        BudgetSummary,
        totalBudgetSummaries;
import 'package:orbit/features/transactions/presentation/transaction_monthly.dart';
import 'package:orbit/shared/ledger/domain/ledger_view.dart';
import 'package:orbit/shared/ledger/domain/money.dart';
import 'package:orbit/shared/ledger/domain/periods.dart';
import 'package:orbit/shared/ledger/presentation/ledger_scope.dart';

double _float(num value) => Float32List.fromList([value.toDouble()]).single;

/// Divide at single precision and round ties to even before narrowing to an integer.
(double ratio, int percent) budgetUsage(int used, int budget) {
  final ratio = budget == 0 ? 0.0 : _float(_float(used) / _float(budget));
  final value = _float(ratio * 100);
  if (value.isNaN) return (ratio, 0);
  if (value >= 2147483647) return (ratio, 2147483647);
  if (value <= -2147483648) return (ratio, -2147483648);
  final floor = value.floor(), fraction = value - value.floor();
  return (
    ratio,
    fraction == 0.5 ? (floor.isEven ? floor : floor + 1) : value.round(),
  );
}

class TransactionTotalView extends StatefulWidget {
  const TransactionTotalView({
    super.key,
    required this.s,
    required this.month,
    required this.onBudgets,
    required this.onBudget,
    required this.onExport,
  });
  final LedgerView s;
  final YearMonth month;
  final VoidCallback onBudgets;
  final ValueChanged<String> onBudget;
  final Future<bool> Function(String name, String csv) onExport;
  @override
  State<TransactionTotalView> createState() => _TransactionTotalViewState();
}

class _TransactionTotalViewState extends State<TransactionTotalView> {
  String? _done;
  Future<void> _export() async {
    try {
      final saved = await widget.onExport(
        'orbit-${widget.month}.csv',
        transactionsCsv(widget.s.txs, widget.s.accounts, widget.s.categories),
      );
      if (mounted && saved) setState(() => _done = 'Exported.');
    } catch (error) {
      final message = error is PlatformException
          ? error.message
          : (error is StateError ? error.message : error.toString());
      if (mounted) setState(() => _done = 'Export failed: $message');
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.s, p = monthPeriod(widget.month, widget.s.settings), summary = widget.s.monthSummary(widget.month);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final privacy = AmountPrivacy.of(context);
    String amount(int value) => privacy.show(money(value, s.mainCurrency));
    return ListView(
      key: const PageStorageKey('money.txs.total'),
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 21),
          child: Column(
            children: [
              SizedBox(
                height: 60,
                child: Row(
                  children: [
                    const Icon(Icons.savings_outlined, size: 22),
                    const SizedBox(width: 8),
                    const Expanded(
                      child: Text(
                        'Budget',
                        style: TextStyle(fontSize: 18, height: 24 / 18),
                      ),
                    ),
                    Flexible(
                      child: Material(
                        color: scheme.surfaceContainerHigh,
                        borderRadius: BorderRadius.circular(OrbitRadius.small),
                        child: InkWell(
                          onTap: widget.onBudgets,
                          child: SizedBox(
                            height: OrbitDimensions.touchTarget,
                            child: Padding(
                              padding: const EdgeInsetsDirectional.only(start: OrbitSpacing.m, end: OrbitSpacing.xs),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Flexible(
                                    child: FittedBox(
                                      fit: BoxFit.scaleDown,
                                      child: Text(
                                        'Budget settings',
                                        maxLines: 1,
                                        style: theme.textTheme.bodyMedium?.copyWith(color: scheme.onSurfaceVariant),
                                      ),
                                    ),
                                  ),
                                  Icon(Icons.chevron_right, size: 18, color: scheme.onSurfaceVariant),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              TransactionBudgetRows(
                s: s,
                month: widget.month,
                onOpen: widget.onBudget,
              ),
            ],
          ),
        ),
        const SizedBox(height: 3),
        Divider(height: 8, thickness: 8, color: scheme.surfaceContainerLow),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 21),
          child: Column(
            children: [
              SizedBox(
                height: 60,
                child: Row(
                  children: [
                    const Icon(Icons.account_balance_wallet_outlined, size: 22),
                    const SizedBox(width: 8),
                    const Expanded(
                      child: Text(
                        'Accounts',
                        style: TextStyle(fontSize: 18, height: 24 / 18),
                      ),
                    ),
                    Text(
                      '${monthDayLabel(p.start)}.${p.start.year} ~ ${monthDayLabel(p.endInclusive)}',
                      style: const TextStyle(fontSize: 12, height: 20 / 12),
                    ),
                  ],
                ),
              ),
              Container(
                decoration: BoxDecoration(
                  border: Border.all(
                    color: scheme.outline.withValues(alpha: 0.6),
                  ),
                  borderRadius: BorderRadius.circular(6),
                ),
                padding: const EdgeInsets.symmetric(
                  horizontal: 18,
                  vertical: 12,
                ),
                child: Column(
                  children: [
                    _SummaryLine(
                      'Compared Expenses (Last month)',
                      summary.comparedToLastMonth == null ? '—' : privacy.show('${summary.comparedToLastMonth}%'),
                    ),
                    _SummaryLine(
                      'Expenses (Cash, Accounts)',
                      amount(summary.cashAccountExpense),
                    ),
                    _SummaryLine(
                      'Expenses (Card, Pay)',
                      '${amount(summary.cardExpense)} (${amount(summary.cardDeposits)})',
                    ),
                    _SummaryLine(
                      'Transfer (Cash, Accounts →)',
                      amount(summary.transferOut),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 21, vertical: 11),
          child: SizedBox(
            height: OrbitDimensions.touchTarget,
            child: OutlinedButton(
              onPressed: _export,
              style: OutlinedButton.styleFrom(
                foregroundColor: scheme.onSurface,
                side: BorderSide(
                  color: scheme.outline.withValues(alpha: 0.6),
                ),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(6),
                ),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(
                    Icons.table_chart_outlined,
                    size: 20,
                    color: scheme.primary,
                  ),
                  const SizedBox(width: 8),
                  const Text(
                    'Export data (CSV for Excel)',
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.normal,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        if (_done != null) Text(_done!, style: Theme.of(context).textTheme.labelMedium),
        const SizedBox(height: 120),
      ],
    );
  }
}

class _SummaryLine extends StatelessWidget {
  const _SummaryLine(this.label, this.value);
  final String label, value;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 5),
    child: Row(
      children: [
        Expanded(
          child: Text(
            label,
            style: Theme.of(context).textTheme.bodyMedium
                ?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
          ),
        ),
        Text(value, style: const TextStyle(fontSize: 13, height: 19 / 13)),
      ],
    ),
  );
}

class TransactionBudgetRows extends StatelessWidget {
  const TransactionBudgetRows({
    super.key,
    required this.s,
    required this.month,
    required this.onOpen,
  });
  final LedgerView s;
  final YearMonth month;
  final ValueChanged<String> onOpen;
  @override
  Widget build(BuildContext context) {
    if (s.budgets.isEmpty) return const SizedBox.shrink();
    if (context.dependOnInheritedWidgetOfExactType<LedgerScope>() == null) {
      return const Text('Budget spending unavailable');
    }
    return BudgetDataBuilder(
      builder: (context, ledger, data) => switch (data) {
        BudgetDataLoading() => const Text('Loading budgets…'),
        BudgetDataUnavailable(:final reason) => Text(
          'Budget spending unavailable · $reason',
        ),
        BudgetDataReady(:final engine) => _rows(
          context,
          ledger,
          totalBudgetSummaries(engine, month, LocalDate.today()),
        ),
      },
    );
  }

  Widget _rows(
    BuildContext context,
    LedgerView ledger,
    List<BudgetSummary> rows,
  ) {
    double? fraction(BudgetSummary row) {
      final p = row.period, today = LocalDate.today();
      return p.contains(today)
          ? (today.epochDay - p.start.epochDay + 1) / (p.endExclusive.epochDay - p.start.epochDay)
          : null;
    }

    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final tokens = OrbitTokens.of(context);
    final privacy = AmountPrivacy.of(context);
    String amount(int value) => privacy.show(money(value, ledger.mainCurrency));
    return Column(
      children: [
        for (final (index, r) in rows.indexed)
          InkWell(
            key: ValueKey('budget:${r.budgetId}:${r.periodKey}'),
            onTap: () {
              final shell = context.getInheritedWidgetOfExactType<OrbitShell>();
              if (shell != null) {
                shell.nav.push<void>(r.detailRoute);
              } else {
                onOpen(r.budgetId);
              }
            },
            child: Column(
              children: [
                if (index == 0 && fraction(r) != null)
                  Padding(
                    padding: const EdgeInsets.only(left: 120),
                    child: Row(
                      children: [
                        Spacer(
                          flex: (fraction(r)!.clamp(0.01, 0.99) * 10000).round(),
                        ),
                        Container(
                          decoration: BoxDecoration(
                            color: scheme.surfaceContainerHigh,
                            borderRadius: BorderRadius.circular(8),
                          ),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 1,
                          ),
                          child: Text(
                            'Today',
                            style: theme.textTheme.labelSmall?.copyWith(color: scheme.onSurfaceVariant),
                          ),
                        ),
                        Spacer(
                          flex: ((1 - fraction(r)!).clamp(0.01, 0.99) * 10000).round(),
                        ),
                      ],
                    ),
                  ),
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Row(
                    children: [
                      SizedBox(
                        width: 120,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              r.label,
                              maxLines: 1,
                              style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                            ),
                            Text(
                              '${r.kind == BudgetPeriodKind.weekly ? 'Weekly' : 'Monthly'} · ${r.basis == BudgetBasis.personalShare ? 'Your share' : 'Ledger'} · ${r.period.start} – ${r.period.endInclusive}',
                              style: OrbitText.caption.copyWith(color: scheme.onSurfaceVariant),
                            ),
                            Text(
                              amount(r.limit),
                              style: const TextStyle(
                                fontSize: 14,
                                height: 19 / 14,
                              ),
                            ),
                          ],
                        ),
                      ),
                      Expanded(
                        child: Column(
                          children: [
                            if (r.percent != null) _bar(context, r, fraction(r)),
                            const SizedBox(height: 3),
                            Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    r.used == null ? 'Unavailable' : '(${amount(r.used!)})',
                                    style: theme.textTheme.bodySmall?.copyWith(color: tokens.income),
                                  ),
                                ),
                                Text(
                                  r.signedRemaining == null ? 'Unavailable' : amount(r.signedRemaining!),
                                  style: TextStyle(
                                    fontSize: 13,
                                    height: 17 / 13,
                                    color: r.used != null && r.limit < r.used! ? tokens.expense : scheme.onSurface,
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                Divider(height: 1, thickness: 1, color: scheme.outlineVariant),
              ],
            ),
          ),
      ],
    );
  }

  Widget _bar(BuildContext context, BudgetSummary summary, double? today) {
    final scheme = Theme.of(context).colorScheme;
    final tokens = OrbitTokens.of(context);
    final percent = summary.percent!;
    final ratio = percent / 100;
    final over = summary.status == BudgetStatus.over;
    return PrivateFinancialChart(
      height: 22,
      child: SizedBox(
        height: 22,
        width: double.infinity,
        child: Stack(
          children: [
            Positioned.fill(child: ColoredBox(color: scheme.surfaceContainerHigh)),
            FractionallySizedBox(
              widthFactor: ratio.clamp(0.0, 1.0),
              heightFactor: 1,
              child: ColoredBox(
                color: (over ? tokens.expense : tokens.income).withValues(alpha: over ? 0.6 : 0.35),
              ),
            ),
            if (today != null)
              Positioned.fill(
                child: FractionallySizedBox(
                  widthFactor: today,
                  alignment: Alignment.centerLeft,
                  child: Align(
                    alignment: Alignment.centerRight,
                    child: SizedBox(
                      width: 1,
                      height: double.infinity,
                      child: ColoredBox(color: scheme.outline),
                    ),
                  ),
                ),
              ),
            Align(
              alignment: Alignment.centerRight,
              child: Padding(
                padding: const EdgeInsets.only(right: 6),
                child: Text(
                  '$percent%',
                  style: TextStyle(
                    fontSize: 12,
                    height: 16 / 12,
                    color: over ? tokens.expense : scheme.onSurface,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
