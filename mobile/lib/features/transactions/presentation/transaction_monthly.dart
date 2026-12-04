import 'package:flutter/material.dart';
import 'package:orbit/core/design_system/page_frame.dart';
import 'package:orbit/core/routing/navigation.dart';
import 'package:orbit/core/theme/theme.dart';
import 'package:orbit/core/utils/dates.dart';
import 'package:orbit/shared/ledger/domain/ledger_view.dart';
import 'package:orbit/shared/ledger/domain/models.dart';
import 'package:orbit/shared/ledger/domain/money.dart';
import 'package:orbit/shared/ledger/domain/periods.dart';

String monthDayLabel(LocalDate date) =>
    '${date.day.toString().padLeft(2, '0')}.${date.month.toString().padLeft(2, '0')}';
const transactionMonthLabels = [
  'Jan',
  'Feb',
  'Mar',
  'Apr',
  'May',
  'Jun',
  'Jul',
  'Aug',
  'Sep',
  'Oct',
  'Nov',
  'Dec',
];

/// Full weeks at the edge overlap the adjacent month.
List<Period> transactionMonthWeeks(Period period, LedgerView s) {
  final weeks = <Period>[];
  for (
    var p = weekPeriod(period.start, s.settings);
    p.start.isBefore(period.endExclusive);
    p = Period(p.endExclusive, p.endExclusive.plusDays(7))
  ) {
    weeks.add(p);
  }
  return weeks.reversed.toList();
}

class MonthlyTransactionList extends StatefulWidget {
  const MonthlyTransactionList({
    super.key,
    required this.s,
    required this.year,
    required this.pool,
    required this.onPick,
  });
  final LedgerView s;
  final int year;
  final List<Tx> pool;
  final ValueChanged<YearMonth> onPick;
  @override
  State<MonthlyTransactionList> createState() => _MonthlyTransactionListState();
}

class _MonthlyTransactionListState extends State<MonthlyTransactionList> {
  late String _expanded;
  OrbitRouteUiState? _ui;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_ui != null) return;
    final ui = _ui = OrbitRouteUiState.maybeOf(context) ?? OrbitRouteUiState();
    _expanded = ui.read<String>('txs.monthly.expanded') ?? monthOf(LocalDate.today(), widget.s.settings).toString();
    ui.write('txs.monthly.expanded', _expanded);
  }

  @override
  Widget build(BuildContext context) {
    final today = LocalDate.today();
    final lastMonth = widget.year == today.year ? today.month : 12;
    final rows = <Widget>[];
    for (var n = lastMonth; n >= 1; n--) {
      final month = YearMonth(widget.year, n);
      final period = monthPeriod(month, widget.s.settings);
      final expanded = _expanded == month.toString();
      final (income, expense) = widget.s.sums(
        widget.pool.where((t) => period.containsEpoch(t.date)),
      );
      rows.add(
        PeriodSummaryRow(
          key: ValueKey('month:$month'),
          label: transactionMonthLabels[n - 1],
          subtitle: expanded ? '${monthDayLabel(period.start)} ~ ${monthDayLabel(period.endInclusive)}' : null,
          income: income,
          expense: expense,
          expanded: expanded,
          week: false,
          currency: widget.s.mainCurrency,
          onClick: () => setState(() {
            _expanded = expanded ? '' : month.toString();
            _ui!.write('txs.monthly.expanded', _expanded);
          }),
        ),
      );
      if (expanded) {
        for (final (index, week) in transactionMonthWeeks(
          period,
          widget.s,
        ).indexed) {
          final (wi, we) = widget.s.sums(
            widget.pool.where((t) => week.containsEpoch(t.date)),
          );
          rows.add(
            PeriodSummaryRow(
              key: ValueKey('week:$month:${week.start}'),
              label: '${monthDayLabel(week.start)} ~ ${monthDayLabel(week.endInclusive)}',
              income: wi,
              expense: we,
              expanded: false,
              week: true,
              showTotalLabel: index == 0,
              currency: widget.s.mainCurrency,
              onClick: () => widget.onPick(month),
            ),
          );
        }
      }
    }
    rows.add(const SizedBox(height: 120));
    return ListView(
      key: const PageStorageKey('money.txs.monthly'),
      children: rows,
    );
  }
}

class PeriodSummaryRow extends StatelessWidget {
  const PeriodSummaryRow({
    super.key,
    required this.label,
    this.subtitle,
    required this.income,
    required this.expense,
    required this.expanded,
    required this.week,
    required this.currency,
    required this.onClick,
    this.showTotalLabel = false,
  });
  final String label, currency;
  final String? subtitle;
  final int income, expense;
  final bool expanded, week, showTotalLabel;
  final VoidCallback onClick;
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final tokens = OrbitTokens.of(context);
    final privacy = AmountPrivacy.of(context);
    Widget figure(String value, TextStyle? style) => FittedBox(
      fit: BoxFit.scaleDown,
      alignment: AlignmentDirectional.centerEnd,
      child: Text(value, maxLines: 1, softWrap: false, style: style),
    );

    return InkWell(
      onTap: onClick,
      child: Container(
        constraints: BoxConstraints(minHeight: expanded ? 51 : OrbitDimensions.touchTarget),
        color: week ? scheme.surfaceContainerLow : Colors.transparent,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: EdgeInsetsDirectional.fromSTEB(week ? 35 : 15, OrbitSpacing.xs, 11, OrbitSpacing.xs),
              child: Row(
                children: [
                  Expanded(
                    flex: 2,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          label,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodyMedium?.copyWith(
                            fontWeight: week ? FontWeight.normal : FontWeight.bold,
                          ),
                        ),
                        if (subtitle != null)
                          Text(
                            subtitle!,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(width: OrbitSpacing.xs),
                  Expanded(
                    flex: 3,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: figure(
                                privacy.show(money(income, currency)),
                                theme.textTheme.bodySmall?.copyWith(color: tokens.income),
                              ),
                            ),
                            const SizedBox(width: OrbitSpacing.xs),
                            Expanded(
                              child: figure(
                                privacy.show(money(expense, currency)),
                                theme.textTheme.bodySmall?.copyWith(color: tokens.expense),
                              ),
                            ),
                          ],
                        ),
                        figure(
                          '${showTotalLabel ? 'Total ' : ''}${privacy.show(money(income - expense, currency))}',
                          theme.textTheme.bodySmall,
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const Divider(height: 1, thickness: 1),
          ],
        ),
      ),
    );
  }
}
