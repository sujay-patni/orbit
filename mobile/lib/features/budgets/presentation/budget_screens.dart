import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:orbit/core/design_system/charts.dart';
import 'package:orbit/core/design_system/components.dart';
import 'package:orbit/core/design_system/layout/orbit_section.dart';
import 'package:orbit/core/design_system/page_frame.dart';
import 'package:orbit/core/design_system/states.dart' show EmptyState;
import 'package:orbit/core/routing/navigation.dart';
import 'package:orbit/core/theme/theme.dart';
import 'package:orbit/core/utils/collections.dart';
import 'package:orbit/core/utils/dates.dart';
import 'package:orbit/core/utils/preconditions.dart';
import 'package:orbit/features/budgets/data/budget_alerts.dart';
import 'package:orbit/features/budgets/data/budget_engine.dart';
import 'package:orbit/features/budgets/data/budget_store.dart';
import 'package:orbit/features/budgets/domain/budget_plan.dart';
import 'package:orbit/features/budgets/presentation/budget_data.dart';
import 'package:orbit/features/budgets/presentation/budget_history_screen.dart' show periodLabel;
import 'package:orbit/features/budgets/presentation/budget_settings_section.dart';
import 'package:orbit/features/onboarding/onboarding.dart' show sampleUnavailable;
import 'package:orbit/features/shared_money/shared_money.dart' show PersonalLoading;
import 'package:orbit/shared/ledger/data/ledger_store.dart';
import 'package:orbit/shared/ledger/domain/budgets.dart';
import 'package:orbit/shared/ledger/domain/ledger_view.dart';
import 'package:orbit/shared/ledger/domain/models.dart';
import 'package:orbit/shared/ledger/domain/money.dart';
import 'package:orbit/shared/ledger/domain/periods.dart';
import 'package:orbit/shared/ledger/presentation/ledger_scope.dart';
import 'package:uuid/uuid.dart';

const _months = [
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
String _monthLabel(YearMonth month) => '${_months[month.month - 1]} ${month.year}';
String _budgetTitle(LedgerView s, Budget? budget) =>
    budget?.categoryId == null ? LedgerView.totalBudget : s.categoryLabel(budget!.categoryId);

Widget _missing(BuildContext context, bool loaded) {
  if (loaded) {
    final route = ModalRoute.of(context);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (context.mounted && route?.isCurrent == true) {
        Navigator.of(context).maybePop();
      }
    });
  }
  return const SizedBox.shrink();
}

/// Budget amounts use the configured current month.
/// Budgets' More options: Set up budgets, then Help when the route has an article.
Future<void> _moreOptions(BuildContext context) async {
  final help = OrbitShell.helpActionOf(context);
  final media = MediaQuery.of(context);
  final value = await showMenu<String>(
    context: context,
    position: RelativeRect.fromLTRB(media.size.width, media.padding.top + OrbitDimensions.headerHeight, 0, 0),
    items: [
      const PopupMenuItem(value: 'setup', child: Text('Set up budgets')),
      if (help != null) const PopupMenuItem(value: 'help', child: Text('Help')),
    ],
  );
  if (!context.mounted) return;
  if (value == 'setup') {
    unawaited(OrbitShell.of(context).nav.push<void>('budgetSetup'));
  } else if (value == 'help') {
    help?.onPressed?.call();
  }
}

class BudgetScreen extends StatelessWidget {
  const BudgetScreen({super.key, this.today});

  /// Optional as-of date for deterministic host verification; production uses the local day.
  final LocalDate? today;

  Future<void> _add(BuildContext context) async {
    final s = LedgerScope.read(context).state;
    final taken = s.budgets.map((b) => b.categoryId).toSet();
    final options = <(String?, String)>[
      (null, 'All'),
      for (final c in s.pickableCategories(TxType.expense).where((c) => c.parentId == null)) (c.id, c.name),
    ].where((c) => !taken.contains(c.$1)).toList();
    final result = await showDialog<(String?, int)>(
      context: context,
      builder: (_) => _AddBudgetDialog(options: options),
    );
    if (!context.mounted || result == null) return;
    final store = LedgerScope.read(context);
    final budgets = store.state.budgets;
    final order = budgets.isEmpty ? 0 : budgets.map((b) => b.sortOrder).reduce((a, b) => a > b ? a : b);
    await store.saveBudget(
      Budget(
        id: const Uuid().v4(),
        categoryId: result.$1,
        amount: result.$2,
        sortOrder: order + 1,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = LedgerScope.of(context).state;
    final month = monthOf(today ?? LocalDate.today(), s.settings);
    final list = sortedStable(
      s.budgets,
      (a, b) => (a.categoryId == null ? -1 : a.sortOrder).compareTo(
        b.categoryId == null ? -1 : b.sortOrder,
      ),
    );
    return PageFrame(
      route: 'budgets',
      child: Column(
        children: [
          OrbitTopBar(
            title: 'Budget Setting',
            back: true,
            actions: [
              // F9 r4 D-r4-1: Set up budgets moves into More options with Help, keeping two slots.
              IconButton(
                tooltip: 'More options',
                onPressed: () => _moreOptions(context),
                icon: const Icon(Icons.more_vert, size: 20),
              ),
              IconButton(
                tooltip: 'Add budget',
                onPressed: () => _add(context),
                icon: const Icon(Icons.add, size: 20),
              ),
            ],
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(OrbitSpacing.gutter, OrbitSpacing.s, OrbitSpacing.gutter, 0),
            child: Text(
              'See progress here or from Total in Money.',
              style: Theme.of(context).textTheme.bodySmall
                  ?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
            ),
          ),
          Expanded(
            child: BudgetDataBuilder(
              builder: (context, ledger, data) {
                final asOf = today ?? LocalDate.today();
                final byId = data is BudgetDataReady
                    ? {for (final x in data.engine.summaries(asOf)) x.budgetId: x}
                    : const <String, BudgetSummary>{};
                const cardMargin = EdgeInsets.fromLTRB(
                  OrbitSpacing.gutter,
                  0,
                  OrbitSpacing.gutter,
                  OrbitSpacing.sectionGap,
                );
                return ListView(
                  padding: const EdgeInsets.only(top: OrbitSpacing.screenTop),
                  children: [
                    if (list.isEmpty) ...[
                      EmptyState(
                        title: 'No budgets yet',
                        actionLabel: 'Add budget',
                        onAction: () => _add(context),
                      ),
                      OrbitCard(
                        margin: cardMargin,
                        child: ListTile(
                          key: const Key('budgets-setup-row'),
                          leading: Icon(Icons.auto_awesome_outlined, color: Theme.of(context).colorScheme.primary),
                          title: const Text('Set up budgets'),
                          subtitle: const Text('Suggestions from your recent spending'),
                          onTap: () => OrbitShell.of(context).nav.push<void>('budgetSetup'),
                        ),
                      ),
                    ],
                    // P5.4 (F9 r5): one card per budget — title row, then its progress line.
                    for (final b in list)
                      OrbitCard(
                        key: ValueKey('budget-card:${b.id}'),
                        margin: cardMargin,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            InkWell(
                              key: ValueKey(b.id),
                              onTap: () =>
                                  OrbitShell.of(context).nav.push<void>('budgetEdit/${Uri.encodeComponent(b.id)}'),
                              child: SizedBox(
                                height: 50,
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(horizontal: 23),
                                  child: Row(
                                    children: [
                                      // Title and "· All" stay together on the left; the amount fills the
                                      // other half so its end alignment puts it beside the chevron.
                                      Expanded(
                                        child: Row(
                                          children: [
                                            Flexible(
                                              child: Text(
                                                _budgetTitle(s, b),
                                                key: ValueKey('budget-title:${b.id}'),
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                style: Theme.of(context).textTheme.bodyMedium,
                                              ),
                                            ),
                                            if (b.categoryId == null)
                                              Text(
                                                ' · All',
                                                style: TextStyle(
                                                  fontSize: 12,
                                                  height: 19 / 12,
                                                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                                                ),
                                              ),
                                          ],
                                        ),
                                      ),
                                      const SizedBox(width: OrbitSpacing.s),
                                      Expanded(
                                        child: FitText(
                                          data is BudgetDataUnavailable
                                              ? 'Unavailable'
                                              : AmountPrivacy.of(
                                                  context,
                                                ).show(money(byId[b.id]?.limit ?? b.amountFor(month), s.mainCurrency)),
                                          minFontSize: 12,
                                          textAlign: TextAlign.end,
                                        ),
                                      ),
                                      Icon(
                                        Icons.keyboard_arrow_right,
                                        size: 18,
                                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                            if (byId[b.id] case final summary?)
                              InkWell(
                                onTap: () => OrbitShell.of(context).nav.push<void>(summary.detailRoute),
                                child: BudgetProgressLine(summary: summary, currency: s.mainCurrency),
                              ),
                          ],
                        ),
                      ),
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

/// Used of limit with a bar, days left and "about ₹X/day left" (PLAN 2.6); "unavailable", never zero.
class BudgetProgressLine extends StatelessWidget {
  const BudgetProgressLine({super.key, required this.summary, required this.currency});
  final BudgetSummary summary;
  final String currency;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tokens = OrbitTokens.of(context);
    final x = summary;
    String shown(int v) => AmountPrivacy.of(context).show(money(v, currency));
    final period = x.kind == BudgetPeriodKind.weekly ? 'Weekly' : 'Monthly';
    final basis = x.basis == BudgetBasis.personalShare ? 'Your share' : 'Ledger';
    final colour = switch (x.status) {
      BudgetStatus.over => tokens.expense,
      BudgetStatus.near => tokens.warning,
      _ => tokens.income,
    };
    final text = x.used == null
        ? 'Spending unavailable · $period · $basis'
        : [
            'Used ${shown(x.used!)} of ${shown(x.limit)}',
            if (x.over! > 0) 'over by ${shown(x.over!)}',
            '${countOf(x.daysLeft, 'day')} left',
            if (x.perDayLeft case final d?) 'about ${shown(d)}/day',
            '$period · $basis',
          ].join(' · ');
    final fired = x.alertsOn && x.firedThresholds.isNotEmpty ? x.firedThresholds.reduce((a, b) => a > b ? a : b) : null;
    return Padding(
      key: ValueKey('budget-progress-${x.budgetId}'),
      padding: const EdgeInsets.only(left: 23, right: 23, bottom: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (x.percent != null)
            LinearProgressIndicator(
              value: (x.percent!.clamp(0, 100)) / 100,
              minHeight: 4,
              color: colour,
              backgroundColor: theme.colorScheme.outlineVariant,
            ),
          const SizedBox(height: 4),
          Text(text, style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
          if (fired != null)
            Text(
              fired >= 100 ? 'Alert: limit reached this period' : 'Alert: $fired% used this period',
              key: ValueKey('budget-alert-${x.budgetId}'),
              style: OrbitText.caption.copyWith(color: fired >= 100 ? tokens.expense : tokens.warning),
            ),
        ],
      ),
    );
  }
}

class _AddBudgetDialog extends StatefulWidget {
  const _AddBudgetDialog({required this.options});
  final List<(String?, String)> options;
  @override
  State<_AddBudgetDialog> createState() => _AddBudgetDialogState();
}

class _AddBudgetDialogState extends State<_AddBudgetDialog> {
  late String? category = widget.options.firstOrNull?.$1;
  final amount = TextEditingController();
  @override
  void dispose() {
    amount.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Add Budget'),
    content: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Picker<String?>(
          label: 'Category',
          shown: widget.options.where((c) => c.$1 == category).firstOrNull?.$2 ?? 'All',
          options: widget.options,
          onPick: (value) => setState(() => category = value),
        ),
        const SizedBox(height: 8),
        TextField(
          controller: amount,
          maxLines: 1,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          inputFormatters: [
            FilteringTextInputFormatter.allow(RegExp('[0-9.]')),
          ],
          decoration: const InputDecoration(
            labelText: 'Default Budget',
            border: OutlineInputBorder(),
          ),
        ),
      ],
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      TextButton(
        onPressed: () {
          final value = parseMoney(amount.text);
          Navigator.pop(context, value == null ? null : (category, value));
        },
        child: const Text('Save'),
      ),
    ],
  );
}

///, including the implied Total Budget line.
class BudgetDetailScreen extends StatefulWidget {
  const BudgetDetailScreen({
    super.key,
    required this.id,
    this.initialMonth,
    this.initialPeriodKey,
  }) : assert((initialMonth == null) != (initialPeriodKey == null));
  final String id;
  final YearMonth? initialMonth;
  final String? initialPeriodKey;
  @override
  State<BudgetDetailScreen> createState() => _BudgetDetailScreenState();
}

class _BudgetDetailScreenState extends State<BudgetDetailScreen> {
  late String selection = widget.initialPeriodKey ?? '${widget.initialMonth}';
  OrbitRouteUiState? _saved;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_saved != null) return;
    _saved = OrbitRouteUiState.maybeOf(context) ?? OrbitRouteUiState();
    final value = _saved!.read<String>('periodKey') ?? _saved!.read<String>('month');
    if (value != null) selection = value;
  }

  YearMonth _monthKey(String key) => YearMonth(int.parse(key.substring(0, 4)), int.parse(key.substring(4)));

  void _select(String next, {required bool monthly}) => setState(() {
    selection = next;
    _saved!.write('periodKey', next);
    if (monthly) _saved!.write('month', next);
  });

  void _move(BudgetEngine? engine, BudgetDetail? detail, int delta) {
    // Preserve monthly arrows while spending loads; never parse an eight-digit week as a month.
    if (detail == null) {
      final key = BudgetEngine.routePeriodKey(selection);
      if (key == null || key.length != 6) return;
      try {
        _select('${_monthKey(key).plusMonths(delta)}', monthly: true);
      } on ArgumentError {
        // Invalid labels follow the missing-route path when inputs finish loading.
      }
      return;
    }
    final summary = detail.summary;
    final String next;
    if (summary.kind == BudgetPeriodKind.weekly) {
      final budget = engine!.budget(widget.id)!;
      final period = delta < 0
          ? engine.previousPeriod(budget, summary.period)
          : engine.nextPeriod(budget, summary.period);
      next = engine.periodKey(budget, period);
    } else {
      next = '${_monthKey(summary.periodKey).plusMonths(delta)}';
    }
    _select(next, monthly: summary.kind == BudgetPeriodKind.monthly);
  }

  @override
  Widget build(BuildContext context) => BudgetDataBuilder(
    builder: (context, s, data) {
      final budget = s.budgets.where((b) => b.id == widget.id).firstOrNull;
      if (budget == null && widget.id != LedgerView.impliedTotal) {
        return _missing(context, s.loaded);
      }
      final engine = data is BudgetDataReady ? data.engine : null;
      // Period validity needs only ledger settings + budget records. This fallback never reads
      // spending or produces a detail/amount while canonical ownership data is unavailable.
      final periods =
          engine ??
          (data.records == null
              ? null
              : BudgetEngine(
                  BudgetInputs(
                    view: s,
                    plans: data.records!.plans,
                    personal: const PersonalLoading(),
                  ),
                ));
      final key = BudgetEngine.routePeriodKey(selection);
      if (key == null) {
        return _missing(context, s.loaded);
      }
      if (budget != null && periods != null && periods.periodForKey(budget, key) == null) {
        return _missing(context, s.loaded);
      }
      final detail = engine?.detailForKey(
        widget.id,
        selection,
        LocalDate.today(),
      );
      if (engine != null && detail == null) {
        return _missing(context, s.loaded);
      }
      final nav = OrbitShell.of(context).nav;
      final summary = detail?.summary;
      final month = summary?.kind == BudgetPeriodKind.monthly ? _monthKey(summary!.periodKey) : null;
      final chart = [
        if (engine != null && detail != null)
          if (month != null)
            for (var i = 1; i <= 12; i++)
              (
                _months[i - 1],
                engine
                    .monthlyDetail(
                      widget.id,
                      YearMonth(month.year, i),
                      LocalDate.today(),
                    )!
                    .summary
                    .limit,
              )
          else
            for (final row in engine.history(budget!, summary!.period.endExclusive).reversed)
              ('${row.period.start.day}/${row.period.start.month}', row.limit),
      ];
      final days = <LocalDate, List<BudgetEntry>>{};
      for (final entry in detail?.entries ?? const <BudgetEntry>[]) {
        days.putIfAbsent(entry.date, () => []).add(entry);
      }
      final orderedDays = sortedStable(days.keys, (a, b) => b.compareTo(a));
      return PageFrame(
        route: summary?.detailRoute ?? 'budget/${widget.id}/$selection',
        child: Column(
          children: [
            OrbitTopBar(
              title: summary?.label ?? _budgetTitle(s, budget),
              back: true,
              actions: [
                PeriodBar(
                  label: summary == null
                      ? 'Budget period'
                      : month == null
                      ? periodLabel(summary.period)
                      : _monthLabel(month),
                  onPrev: () {
                    _move(engine, detail, -1);
                  },
                  onNext: () {
                    _move(engine, detail, 1);
                  },
                ),
                IconButton(
                  tooltip: 'Edit budget',
                  onPressed: () => nav.push<void>(
                    budget == null ? 'budgets' : 'budgetEdit/${Uri.encodeComponent(budget.id)}',
                  ),
                  icon: const Icon(Icons.edit_outlined, size: 20),
                ),
              ],
            ),
            Expanded(
              child: switch (data) {
                BudgetDataLoading() => const EmptyNote('Loading budget…'),
                BudgetDataUnavailable(:final reason) => EmptyNote(
                  reason,
                  key: const Key('budget-detail-unavailable'),
                ),
                BudgetDataReady() => ListView(
                  key: const PageStorageKey('budget-detail'),
                  padding: EdgeInsets.zero,
                  children: [
                    Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 8,
                      ),
                      child: Text(
                        '${periodLabel(summary!.period)} · ${summary.basis == BudgetBasis.personalShare ? 'Your share' : 'Ledger'}',
                        key: const Key('budget-detail-period-basis'),
                        style: OrbitText.dim(context, OrbitText.caption),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: SizedBox(
                        height: 47,
                        child: Row(
                          children: [
                            Expanded(
                              child: SummaryCell(
                                label: 'Budget',
                                value: money(summary.limit, s.mainCurrency),
                                color: Theme.of(context).colorScheme.onSurface,
                              ),
                            ),
                            Expanded(
                              child: SummaryCell(
                                label: 'Used Amount',
                                value: summary.used == null ? 'Unavailable' : money(summary.used!, s.mainCurrency),
                                color: OrbitTokens.of(context).expense,
                              ),
                            ),
                            Expanded(
                              child: SummaryCell(
                                label: 'Remaining',
                                value: summary.used == null
                                    ? 'Unavailable'
                                    : money(
                                        summary.limit - summary.used!,
                                        s.mainCurrency,
                                      ),
                                color: summary.over != null && summary.over! > 0
                                    ? OrbitTokens.of(context).expense
                                    : Theme.of(context).colorScheme.onSurface,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    Divider(height: 1, thickness: 1, color: Theme.of(context).colorScheme.outlineVariant),
                    Padding(
                      padding: const EdgeInsets.only(right: 12, top: 8),
                      child: LineChart(
                        points: chart,
                        color: Theme.of(context).colorScheme.primary,
                        showValues: false,
                        plotHeight: 154,
                        currency: s.mainCurrency,
                        hollow: month == null ? 11 : month.month - 1,
                      ),
                    ),
                    Divider(height: 8, thickness: 8, color: Theme.of(context).colorScheme.surfaceContainerLow),
                    if (detail!.entries == null)
                      const EmptyNote('Spending unavailable.')
                    else if (detail.entries!.isEmpty)
                      const EmptyNote('No data available.'),
                    for (final day in orderedDays) ...[
                      DayHeader(
                        day: day,
                        income: 0,
                        expense: days[day]!.fold<int>(
                          0,
                          (sum, e) => sum + e.amount,
                        ),
                        currency: s.mainCurrency,
                      ),
                      for (final entry in days[day]!) _entry(context, s, entry),
                    ],
                    const RouteHelpLink(topic: 'budgets'),
                    const SizedBox(height: 32),
                  ],
                ),
              },
            ),
          ],
        ),
      );
    },
  );

  Widget _entry(BuildContext context, LedgerView ledger, BudgetEntry entry) {
    final nav = OrbitShell.of(context).nav;
    final personal = entry.personal;
    final tx = ledger.txs.where((t) => t.id == entry.sourceTxId).firstOrNull;
    if (personal == null &&
        tx != null &&
        tx.amount == entry.amount &&
        tx.originalAmount == null &&
        ledger.accountById[tx.accountId]?.currency == ledger.mainCurrency) {
      return TxRow(
        key: ValueKey(entry.id),
        t: tx,
        s: ledger,
        onClick: () => nav.openTx<void>(tx.id),
      );
    }
    // A canonical own-share row can differ from its source transaction in both amount and date.
    // Keep its reporting identity; do not construct a Tx just to use the ledger row widget.
    return ListTile(
      key: ValueKey(personal == null ? entry.id : 'budget-entry-${entry.id}'),
      title: Text(
        personal?.label ?? (tx != null && tx.note.trim().isNotEmpty ? tx.note : ledger.categoryLabel(entry.categoryId)),
        style: OrbitText.on(context, OrbitText.row),
      ),
      subtitle: Text(
        ledger.categoryLabel(entry.categoryId),
        style: OrbitText.dim(context, OrbitText.rowSecondary),
      ),
      trailing: Text(
        AmountPrivacy.of(context).show(money(entry.amount, ledger.mainCurrency)),
        style: OrbitText.on(context, OrbitText.row),
      ),
      onTap: personal?.itemId != null
          ? () => nav.push<void>(
              'people?item=${Uri.encodeQueryComponent(personal!.itemId!)}',
            )
          : tx == null
          ? null
          : () => nav.openTx<void>(tx.id),
    );
  }
}

/// The route wraps this editor in AmountEditorReveal.
class BudgetEditScreen extends StatefulWidget {
  const BudgetEditScreen({super.key, required this.id});
  final String id;
  @override
  State<BudgetEditScreen> createState() => _BudgetEditScreenState();
}

class _BudgetEditScreenState extends State<BudgetEditScreen> {
  int? _year;
  OrbitRouteUiState? _saved;

  /// The dataset this screen opened on: a settings save or delete after a restore is refused.
  late int _generation;
  String? _settingsError;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_saved != null) return;
    _generation = LedgerScope.read(context).runtime.datasetGeneration.value;
    _saved = OrbitRouteUiState.maybeOf(context) ?? OrbitRouteUiState();
    _year = _saved!.read<int>('year');
  }

  void _setYear(int value) => setState(() {
    _year = value;
    _saved!.write('year', value);
  });

  Future<void> _amount(
    Budget budget,
    YearMonth currentMonth,
    YearMonth? target,
  ) async {
    final text = await showNameDialog(
      context,
      title: target == null ? 'Default Budget' : _monthLabel(target),
      initial: minorToInput(
        target == null ? budget.defaultAmount : budget.amountFor(target),
      ),
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
      accept: (text) => parseMoney(text) != null,
    );
    if (!mounted || text == null) return;
    final amount = parseMoney(text)!;
    await LedgerScope.read(context).saveBudget(
      target == null ? budget.withDefaultAmount(amount, currentMonth) : budget.withMonthAmount(target, amount),
    );
  }

  /// Settings of an existing budget: F3's own row only (rulings 3).
  Future<void> _savePlan(BudgetPlan plan) async {
    final store = LedgerScope.read(context);
    String? error;
    try {
      await BudgetStore(store.runtime, expectedDatasetGeneration: _generation).savePlan(plan);
    } on RuleViolation catch (e) {
      error = e.message;
    } catch (_) {
      error = 'Could not save the budget settings. Please try again.';
    }
    if (mounted) setState(() => _settingsError = error);
  }

  Future<int?> _askAmount(String title, int initial) async {
    final text = await showNameDialog(
      context,
      title: title,
      initial: minorToInput(initial),
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
      accept: (text) => parseMoney(text) != null,
    );
    return text == null ? null : parseMoney(text);
  }

  /// Switching to Weekly asks for the weekly amount; the monthly one is never divided up.
  Future<void> _weekly(BudgetPlan plan, Budget budget, int weekStartDay) async {
    final amount = await _askAmount('Weekly budget', budget.defaultAmount);
    if (!mounted || amount == null) return;
    await _savePlan(BudgetSettingsEdits.weekly(plan, weekStartDay, amount, LocalDate.today()));
  }

  /// Opt-in (B2): the permission is asked only from this toggle; refused or blocked keeps it off.
  Future<void> _notify(BudgetPlan plan, bool on) async {
    if (LedgerScope.read(context).runtime.sampleMode) {
      setState(() => _settingsError = sampleUnavailable);
      return;
    }
    final why = on ? await optInToNotifications(BudgetNotifier.current) : null;
    if (!mounted) return;
    if (why != null) return setState(() => _settingsError = why);
    await _savePlan(plan.copyWith(notify: on));
  }

  Future<void> _weekAmount(BudgetPlan plan, Budget budget, LocalDate thisWeek, {required bool onlyThisWeek}) async {
    final amount = await _askAmount(
      onlyThisWeek ? 'This week' : 'Default weekly budget',
      plan.weekAmountFor(onlyThisWeek ? thisWeek : thisWeek.plusWeeks(1), budget.amount),
    );
    if (!mounted || amount == null) return;
    await _savePlan(
      onlyThisWeek
          ? plan.withWeekAmount(thisWeek, amount, budget.amount)
          : plan.withWeekDefault(thisWeek, amount, budget.amount),
    );
  }

  /// The budget, its settings and its fired alerts go in one `store.atomic` block (PLAN 5.5).
  Future<void> _delete(Budget budget) async {
    final confirmed = await confirmDelete(context);
    if (!mounted || !confirmed) return;
    final store = LedgerScope.read(context);
    final result = await store.atomic(_generation, (w) async {
      await w.deleteBudget(budget.id);
      await BudgetStore.removeInTransaction(store.runtime.db, budget.id);
    });
    if (result case Refused(:final message) || Failed(:final message)) {
      if (mounted) setState(() => _settingsError = message);
      return;
    }
    if (mounted && ModalRoute.of(context)?.isCurrent == true) {
      Navigator.of(context).maybePop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = LedgerScope.of(context).state;
    final budget = s.budgets.where((b) => b.id == widget.id).firstOrNull;
    if (budget == null) return _missing(context, s.loaded);
    final currentMonth = monthOf(LocalDate.today(), s.settings);
    final year = _year ??= currentMonth.year;
    return PageFrame(
      route: 'budgetEdit/${widget.id}',
      child: Column(
        children: [
          OrbitTopBar(
            title: _budgetTitle(s, budget),
            back: true,
            actions: [
              PeriodBar(
                label: '$year',
                onPrev: () => _setYear(year - 1),
                onNext: () => _setYear(year + 1),
              ),
              // F9 r4 D-r4-1: Budget history moves into More options with Help; Delete stays direct.
              PopupMenuButton<String>(
                tooltip: 'More options',
                icon: const Icon(Icons.more_vert, size: 20),
                onSelected: (value) {
                  if (value == 'history') {
                    OrbitShell.of(context).nav.push<void>('budgetHistory/${Uri.encodeComponent(budget.id)}');
                  } else {
                    OrbitShell.helpActionOf(context)?.onPressed?.call();
                  }
                },
                itemBuilder: (_) => [
                  const PopupMenuItem(value: 'history', child: Text('Budget history')),
                  if (OrbitShell.helpActionOf(context) != null) const PopupMenuItem(value: 'help', child: Text('Help')),
                ],
              ),
              IconButton(
                tooltip: 'Delete budget',
                onPressed: () => _delete(budget),
                icon: const Icon(Icons.delete_outline, size: 20),
              ),
            ],
          ),
          Expanded(
            child: BudgetDataBuilder(
              builder: (context, ledger, data) {
                final records = data.records;
                final plan = records == null ? null : records.plans[budget.id] ?? BudgetPlan.legacy(budget.id);
                final engine = data is BudgetDataReady ? data.engine : null;
                final today = LocalDate.today();
                final weekly = plan?.kind == BudgetPeriodKind.weekly;
                final thisWeek = weekly ? today.previousOrSame(plan!.weekStartDay) : today;
                return ListView(
                  key: const PageStorageKey('budget-editor'),
                  padding: EdgeInsets.zero,
                  children: [
                    if (plan == null)
                      const EmptyNote('Loading budget settings…')
                    else
                      BudgetSettingsSection(
                        plan: plan,
                        periodStart:
                            engine?.periodOf(budget, today).start ??
                            (weekly ? thisWeek : monthPeriod(currentMonth, s.settings).start),
                        onSave: _savePlan,
                        onWeekly: (d) => _weekly(plan, budget, d),
                        onNotify: (on) => _notify(plan, on),
                        error: _settingsError,
                      ),
                    Divider(height: 8, thickness: 8, color: Theme.of(context).colorScheme.surfaceContainerLow),
                    if (weekly) ...[
                      _BudgetLineRow(
                        label: 'Default weekly budget',
                        value: money(plan!.weekAmountFor(thisWeek.plusWeeks(1), budget.amount), s.mainCurrency),
                        bold: true,
                        onTap: () => _weekAmount(plan, budget, thisWeek, onlyThisWeek: false),
                      ),
                      _BudgetLineRow(
                        label: 'This week',
                        value: money(plan.weekAmountFor(thisWeek, budget.amount), s.mainCurrency),
                        current: true,
                        onTap: () => _weekAmount(plan, budget, thisWeek, onlyThisWeek: true),
                      ),
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 23, vertical: 10),
                        child: Text(
                          'A changed default applies from next week. "This week" changes only this week.',
                          style: OrbitText.dim(context, OrbitText.rowSecondary),
                        ),
                      ),
                    ] else ...[
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 23, vertical: 14),
                        child: Text(
                          'A changed Default Budget applies from next month. Tap a month to change only that month.',
                          style: TextStyle(
                            fontSize: 12,
                            height: 16 / 12,
                            color: Theme.of(context).colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ),
                      Divider(height: 8, thickness: 8, color: Theme.of(context).colorScheme.surfaceContainerLow),
                      _BudgetLineRow(
                        label: 'Default Budget',
                        value: money(budget.defaultAmount, s.mainCurrency),
                        bold: true,
                        onTap: () => _amount(budget, currentMonth, null),
                      ),
                      Divider(height: 8, thickness: 8, color: Theme.of(context).colorScheme.surfaceContainerLow),
                      for (var m = 12; m >= 1; m--)
                        _BudgetLineRow(
                          label: _monthLabel(YearMonth(year, m)),
                          value: money(
                            budget.amountFor(YearMonth(year, m)),
                            s.mainCurrency,
                          ),
                          current: YearMonth(year, m) == currentMonth,
                          onTap: () => _amount(budget, currentMonth, YearMonth(year, m)),
                        ),
                    ],
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _BudgetLineRow extends StatelessWidget {
  const _BudgetLineRow({
    required this.label,
    required this.value,
    required this.onTap,
    this.bold = false,
    this.current = false,
  });
  final String label, value;
  final VoidCallback onTap;
  final bool bold, current;
  @override
  Widget build(BuildContext context) => Column(
    children: [
      InkWell(
        onTap: onTap,
        child: SizedBox(
          height: 48,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 23),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    label,
                    style: TextStyle(
                      fontSize: 14,
                      height: 19 / 14,
                      color: current ? Theme.of(context).colorScheme.primary : Theme.of(context).colorScheme.onSurface,
                      fontWeight: bold ? FontWeight.w500 : null,
                    ),
                  ),
                ),
                Text(
                  AmountPrivacy.of(context).show(value),
                  style: const TextStyle(fontSize: 14, height: 19 / 14),
                ),
              ],
            ),
          ),
        ),
      ),
      Divider(height: 1, thickness: 1, color: Theme.of(context).colorScheme.outlineVariant),
    ],
  );
}
