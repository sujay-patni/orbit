import 'package:flutter/material.dart';
import 'package:orbit/core/design_system/charts.dart';
import 'package:orbit/core/design_system/components.dart';
import 'package:orbit/core/design_system/page_frame.dart';
import 'package:orbit/core/routing/navigation.dart';
import 'package:orbit/core/theme/theme.dart';
import 'package:orbit/core/utils/checked_math.dart';
import 'package:orbit/core/utils/collections.dart';
import 'package:orbit/core/utils/dates.dart';
import 'package:orbit/features/transactions/transactions.dart' show transactionMonthLabels;
import 'package:orbit/shared/ledger/data/ledger_store.dart';
import 'package:orbit/shared/ledger/domain/ledger_view.dart';
import 'package:orbit/shared/ledger/domain/models.dart';
import 'package:orbit/shared/ledger/domain/money.dart';
import 'package:orbit/shared/ledger/domain/periods.dart';
import 'package:orbit/shared/ledger/presentation/ledger_scope.dart';

Period statsPeriodRange(LedgerView s, StatsPeriod p) => switch (p.kind) {
  StatsPeriod.weekly => weekPeriod(p.anchor, s.settings),
  StatsPeriod.annually => yearPeriod(p.anchor.year, s.settings),
  StatsPeriod.period => Period(
    p.customStart ?? p.anchor.firstDayOfMonth(),
    (p.customEnd ?? p.anchor).plusDays(1),
  ),
  _ => monthPeriod(monthOf(p.anchor, s.settings), s.settings),
};

StatsPeriod shiftStatsPeriod(StatsPeriod p, int n) {
  if (p.kind == StatsPeriod.period) {
    final start = p.customStart ?? p.anchor, end = p.customEnd ?? p.anchor;
    final days = end.epochDay - start.epochDay + 1;
    return StatsPeriod(
      kind: p.kind,
      anchor: p.anchor,
      customStart: start.plusDays(days * n),
      customEnd: end.plusDays(days * n),
    );
  }
  return StatsPeriod(
    kind: p.kind,
    customStart: p.customStart,
    customEnd: p.customEnd,
    anchor: switch (p.kind) {
      StatsPeriod.weekly => p.anchor.plusWeeks(n),
      StatsPeriod.annually => p.anchor.plusYears(n),
      _ => p.anchor.plusMonths(n),
    },
  );
}

String _md(LocalDate d, {bool year = false}) =>
    '${d.month.toString().padLeft(2, '0')}.${d.day.toString().padLeft(2, '0')}${year ? '.${(d.year % 100).toString().padLeft(2, '0')}' : ''}';
String statsLabel(LedgerView s, StatsPeriod p) {
  final r = statsPeriodRange(s, p), month = monthOf(p.anchor, s.settings);
  return switch (p.kind) {
    StatsPeriod.monthly => '${transactionMonthLabels[month.month - 1]} ${month.year}',
    StatsPeriod.annually => '${p.anchor.year}',
    _ => '${_md(r.start, year: true)} ~ ${_md(r.endInclusive, year: true)}',
  };
}

typedef StatSlice = ({String key, String name, int amount, Color color});
List<StatSlice> statSlices(
  LedgerView s,
  Iterable<Tx> txs,
  String type, {
  bool sub = false,
}) {
  final totals = <(String, String), int>{};
  for (final tx in txs) {
    final f = s.flowOf(tx, lump: false);
    final amount = type == TxType.income ? f.income : f.expense;
    if (amount == 0) continue;
    final group = s.statGroup(tx, sub: sub);
    totals[group] = (totals[group] ?? 0) + amount;
  }
  final rows = sortedStable(
    totals.entries,
    (a, b) => b.value.compareTo(a.value),
  );
  return [
    for (final (i, row) in rows.indexed)
      (
        key: row.key.$1,
        name: row.key.$2,
        amount: row.value,
        color: chartColors[i % chartColors.length],
      ),
  ];
}

/// The pie's box (§3.9): the painter's radius is 0.3 × the shorter side and labels reach 1.25 × the radius,
/// so 260 dp leaves about 20 dp above the labels instead of the 300 dp box's empty band.
const statsPieHeight = 260.0;

class StatsScreen extends StatefulWidget {
  const StatsScreen({super.key});
  @override
  State<StatsScreen> createState() => _StatsScreenState();
}

class _StatsScreenState extends State<StatsScreen> {
  OrbitRouteUiState? _ui;
  String _type = TxType.expense;
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_ui != null) return;
    final ui = _ui = OrbitRouteUiState.maybeOf(context) ?? OrbitRouteUiState();
    _type = ui.read<String>('stats.type') ?? TxType.expense;
  }

  Future<void> _period(String kind) async {
    final store = LedgerScope.read(context);
    final p = store.statsPeriod.value;
    StatsPeriod update({LocalDate? start, LocalDate? end}) => StatsPeriod(
      kind: kind,
      anchor: p.anchor,
      customStart: start ?? p.customStart,
      customEnd: end ?? p.customEnd,
    );
    if (kind != StatsPeriod.period) {
      store.statsPeriod.value = update();
      return;
    }
    final start = await showOrbitDatePicker(context, p.anchor);
    if (!mounted || start == null) return;
    final end = maxDate(start, p.customEnd ?? start);
    store.statsPeriod.value = update(start: start, end: end);
    final pickedEnd = await showOrbitDatePicker(context, p.anchor);
    if (!mounted || pickedEnd == null) return;
    store.statsPeriod.value = update(
      start: start,
      end: maxDate(pickedEnd, start),
    );
  }

  @override
  Widget build(BuildContext context) {
    final store = LedgerScope.of(context), s = store.state, nav = OrbitShell.of(context).nav;
    return ValueListenableBuilder<StatsPeriod>(
      valueListenable: store.statsPeriod,
      builder: (context, p, _) {
        final txs = s.inPeriod(statsPeriodRange(s, p));
        final (income, expense) = s.statSums(txs);
        final slices = statSlices(s, txs, _type);
        final shares = chartShares([for (final row in slices) row.amount]);
        final privacy = AmountPrivacy.of(context);
        return PageFrame(
          route: 'stats',
          onBack: () => nav.openMoney('txs'),
          child: Column(
            children: [
              OrbitTopBar(
                title: '',
                titleContent: PeriodBar(
                  label: statsLabel(s, p),
                  onPrev: () => store.statsPeriod.value = shiftStatsPeriod(p, -1),
                  onNext: () => store.statsPeriod.value = shiftStatsPeriod(p, 1),
                ),
                actions: [
                  PopupMenuButton<String>(
                    tooltip: 'Choose period',
                    onSelected: _period,
                    itemBuilder: (_) => [
                      for (final kind in [
                        StatsPeriod.weekly,
                        StatsPeriod.monthly,
                        StatsPeriod.annually,
                        StatsPeriod.period,
                      ])
                        PopupMenuItem(value: kind, child: Text(kind)),
                    ],
                    child: Padding(
                      padding: const EdgeInsets.only(right: 14),
                      child: OutlinedButton(
                        onPressed: null,
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              p.kind,
                              style: Theme.of(context).textTheme.labelLarge
                                  ?.copyWith(color: Theme.of(context).colorScheme.onSurface),
                            ),
                            const Icon(Icons.keyboard_arrow_down, size: 16),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              OrbitTabStrip(
                labels: [
                  'Income  ${privacy.show(money(income, s.mainCurrency))}',
                  'Expenses  ${privacy.show(money(expense, s.mainCurrency))}',
                  'My share',
                ],
                selected: _type == TxType.income ? 0 : 1,
                weights: const [12, 12, 8],
                labelHeight: 40,
                onSelect: (tab) {
                  if (tab == 2) {
                    nav.push<void>('personal-spending');
                    return;
                  }
                  setState(() {
                    _type = tab == 0 ? TxType.income : TxType.expense;
                    _ui!.write('stats.type', _type);
                  });
                },
              ),
              Expanded(
                child: SwipePeriod(
                  enabled: s.settings.swipeChangesPeriod,
                  onPrev: () => store.statsPeriod.value = shiftStatsPeriod(p, -1),
                  onNext: () => store.statsPeriod.value = shiftStatsPeriod(p, 1),
                  child: ListView(
                    key: const PageStorageKey('money.stats'),
                    // Explicit: a null padding would add the status-bar inset again under the tabs (§3.9).
                    padding: EdgeInsets.zero,
                    children: [
                      LabelledPie(
                        slices: [
                          for (final row in slices) (row.name, row.amount, row.color),
                        ],
                        height: statsPieHeight,
                      ),
                      Divider(
                        height: 9,
                        thickness: 9,
                        color: Theme.of(context).colorScheme.surfaceContainerLow,
                      ),
                      if (slices.isEmpty) const EmptyNote('No data available.'),
                      for (final (index, row) in slices.indexed)
                        Column(
                          children: [
                            InkWell(
                              key: ValueKey('slice:${row.key}'),
                              onTap: () => nav.push<void>(
                                'catstats/${Uri.encodeComponent(row.key)}/$_type',
                              ),
                              child: Container(
                                constraints: const BoxConstraints(
                                  minHeight: 48,
                                ),
                                padding: const EdgeInsets.fromLTRB(
                                  15,
                                  4,
                                  20,
                                  4,
                                ),
                                child: Row(
                                  children: [
                                    Container(
                                      width: 38,
                                      color: row.color,
                                      padding: const EdgeInsets.symmetric(
                                        vertical: 3,
                                      ),
                                      child: FitText(
                                        privacy.show(
                                          '${roundHalfUp(shares[index] * 100)}%',
                                        ),
                                        color: Colors.black,
                                        fontSize: 12,
                                        minFontSize: 7,
                                        textAlign: TextAlign.center,
                                      ),
                                    ),
                                    Expanded(
                                      child: Padding(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 12,
                                        ),
                                        child: Text(
                                          row.name,
                                          style: const TextStyle(fontSize: 14),
                                        ),
                                      ),
                                    ),
                                    Text(
                                      privacy.show(
                                        money(row.amount, s.mainCurrency),
                                      ),
                                      style: const TextStyle(fontSize: 14),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                            Divider(height: 1, color: Theme.of(context).colorScheme.outlineVariant),
                          ],
                        ),
                      // F4's review for the month on screen (owner, phone session 18 Nov: a row under
                      // the list; a top-bar icon squeezed the period label).
                      if (p.kind == StatsPeriod.monthly)
                        InkWell(
                          key: const Key('stats-monthly-review'),
                          onTap: () => nav.push<void>(
                            'monthly-review?month=${monthOf(p.anchor, s.settings)}',
                          ),
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(
                              minHeight: OrbitDimensions.touchTarget,
                            ),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: OrbitSpacing.l,
                              ),
                              child: Row(
                                children: [
                                  Icon(
                                    Icons.fact_check_outlined,
                                    size: 20,
                                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                                  ),
                                  const SizedBox(width: OrbitSpacing.m),
                                  Expanded(
                                    child: Text(
                                      'Monthly review · ${statsLabel(s, p)}',
                                      style: Theme.of(context).textTheme.bodyMedium,
                                    ),
                                  ),
                                  Icon(
                                    Icons.chevron_right,
                                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      const RouteHelpLink(topic: 'Stats'),
                      const SizedBox(height: 32),
                    ],
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class CategoryStatsScreen extends StatefulWidget {
  const CategoryStatsScreen({
    super.key,
    required this.categoryKey,
    required this.type,
  });
  final String categoryKey, type;
  @override
  State<CategoryStatsScreen> createState() => _CategoryStatsScreenState();
}

class _CategoryStatsScreenState extends State<CategoryStatsScreen> {
  OrbitRouteUiState? _ui;
  String? _sub;
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_ui != null) return;
    final ui = _ui = OrbitRouteUiState.maybeOf(context) ?? OrbitRouteUiState();
    _sub = ui.contains('category.sub') ? ui.read<String>('category.sub') : null;
  }

  void _select(String? sub) => setState(() {
    _sub = sub;
    _ui!.write('category.sub', sub);
  });
  @override
  Widget build(BuildContext context) {
    final store = LedgerScope.of(context), s = store.state, nav = OrbitShell.of(context).nav;
    return ValueListenableBuilder<StatsPeriod>(
      valueListenable: store.statsPeriod,
      builder: (context, p, _) {
        int amount(Tx tx) {
          final f = s.flowOf(tx, lump: false);
          return widget.type == TxType.income ? f.income : f.expense;
        }

        bool inGroup(Tx tx) => amount(tx) != 0 && s.statGroup(tx).$1 == widget.categoryKey;
        bool selected(Tx tx) => inGroup(tx) && (_sub == null || s.statGroup(tx, sub: true).$1 == _sub);
        final all = s.inPeriod(statsPeriodRange(s, p)).where(inGroup).toList();
        final txs = all.where(selected);
        final subs = statSlices(s, all, widget.type, sub: true);
        final total = subs.fold(0, (n, row) => n + row.amount);
        final shares = chartShares([for (final row in subs) row.amount]);
        final name =
            s.categoryById[widget.categoryKey]?.name ??
            s
                .accountById[widget.categoryKey.replaceFirst(
                  RegExp('^acct:'),
                  '',
                )]
                ?.name ??
            LedgerView.modifiedBal;
        final trend = [
          for (var n = 7; n >= 0; n--)
            (() {
              final previous = shiftStatsPeriod(p, -n), range = statsPeriodRange(s, previous);
              final value = s.inPeriod(range).where(selected).fold(0, (sum, tx) => sum + amount(tx));
              return (
                previous.kind == StatsPeriod.annually
                    ? '${previous.anchor.year}'
                    : previous.kind == StatsPeriod.monthly
                    ? transactionMonthLabels[range.start.month - 1]
                    : _md(range.start),
                value,
              );
            })(),
        ];
        final days = <LocalDate, List<Tx>>{};
        for (final tx in txs) {
          days.putIfAbsent(LocalDate.fromEpochMs(tx.date), () => []).add(tx);
        }
        final dayKeys = days.keys.toList()..sort((a, b) => b.compareTo(a));
        final privacy = AmountPrivacy.of(context);
        Widget subLine(String label, int percent, int value, String? key) => Material(
          color: _sub == key ? Theme.of(context).colorScheme.primaryContainer : Colors.transparent,
          child: InkWell(
            key: ValueKey('sub:${key ?? 'all'}'),
            onTap: () => _select(key),
            child: Container(
              constraints: const BoxConstraints(minHeight: 48),
              padding: const EdgeInsets.symmetric(horizontal: 30),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      label,
                      style: const TextStyle(fontSize: 12),
                    ),
                  ),
                  SizedBox(
                    width: 50,
                    child: Text(
                      privacy.show('$percent%'),
                      style: Theme.of(context).textTheme.bodySmall
                          ?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
                    ),
                  ),
                  Expanded(
                    child: Text(
                      privacy.show(money(value, s.mainCurrency)),
                      textAlign: TextAlign.end,
                      style: const TextStyle(fontSize: 12),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
        return PageFrame(
          route: 'catstats/${widget.categoryKey}/${widget.type}',
          child: Column(
            children: [
              OrbitTopBar(
                title: name,
                actions: [
                  PeriodBar(
                    label: statsLabel(s, p),
                    onPrev: () => store.statsPeriod.value = shiftStatsPeriod(p, -1),
                    onNext: () => store.statsPeriod.value = shiftStatsPeriod(p, 1),
                  ),
                ],
              ),
              Expanded(
                child: ListView(
                  key: const PageStorageKey('money.catstats'),
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(21, 15, 0, 15),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Total Balance',
                            style: Theme.of(context).textTheme.bodySmall
                                ?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
                          ),
                          Text(
                            privacy.show(money(total, s.mainCurrency)),
                            style: const TextStyle(
                              fontSize: 24,
                              height: 32 / 24,
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (s.settings.subcategories) ...[
                      subLine('All', 100, total, null),
                      for (final (index, row) in subs.indexed)
                        subLine(
                          row.name,
                          roundHalfUp(shares[index] * 100),
                          row.amount,
                          row.key,
                        ),
                    ],
                    LineChart(
                      points: trend,
                      color: widget.type == TxType.income
                          ? OrbitTokens.of(context).income
                          : OrbitTokens.of(context).expense,
                      showValues: false,
                      plotHeight: 154,
                      currency: s.mainCurrency,
                    ),
                    for (final day in dayKeys) ...[
                      DayHeader(
                        day: day,
                        income: s.sums(days[day]!).$1,
                        expense: s.sums(days[day]!).$2,
                        currency: s.mainCurrency,
                      ),
                      for (final tx in days[day]!) TxRow(t: tx, s: s, onClick: () => nav.openTx<void>(tx.id)),
                    ],
                    const RouteHelpLink(topic: 'Stats'),
                    const SizedBox(height: 32),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}
