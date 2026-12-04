import 'dart:async';

import 'package:flutter/material.dart';
import 'package:orbit/core/design_system/charts.dart';
import 'package:orbit/core/design_system/components.dart';
import 'package:orbit/core/design_system/display/money_text.dart';
import 'package:orbit/core/design_system/display/orbit_list_row.dart';
import 'package:orbit/core/design_system/display/transaction_row.dart';
import 'package:orbit/core/design_system/format/orbit_format.dart';
import 'package:orbit/core/design_system/format/orbit_number_format.dart';
import 'package:orbit/core/design_system/inputs/amount/amount_controller.dart';
import 'package:orbit/core/design_system/inputs/amount/amount_keypad.dart' show CurrencyOption;
import 'package:orbit/core/design_system/inputs/amount/money_field.dart';
import 'package:orbit/core/design_system/inputs/orbit_button.dart';
import 'package:orbit/core/design_system/inputs/validation_message.dart';
import 'package:orbit/core/design_system/layout/orbit_scaffold.dart';
import 'package:orbit/core/design_system/layout/orbit_section.dart';
import 'package:orbit/core/design_system/page_frame.dart';
import 'package:orbit/core/design_system/pickers/orbit_sheet.dart';
import 'package:orbit/core/routing/navigation.dart';
import 'package:orbit/core/theme/theme.dart';
import 'package:orbit/core/utils/dates.dart';
import 'package:orbit/features/transactions/transactions.dart' show transactionMonthLabels;
import 'package:orbit/shared/ledger/domain/ledger_balances.dart';
import 'package:orbit/shared/ledger/domain/ledger_view.dart';
import 'package:orbit/shared/ledger/domain/models.dart';
import 'package:orbit/shared/ledger/domain/money.dart';
import 'package:orbit/shared/ledger/domain/periods.dart';
import 'package:orbit/shared/ledger/presentation/ledger_scope.dart';

Period accountPeriod(LedgerView s, Account account, YearMonth month) =>
    account.isCard ? cardCycleOfMonth(month, account.statementDay ?? 1) : monthPeriod(month, s.settings);

YearMonth accountMonthOf(LedgerView s, Account account, LocalDate day) =>
    account.isCard ? cardCycleMonth(day, account.statementDay ?? 1) : monthOf(day, s.settings);

String _date(LocalDate day, {bool year = false, bool monthFirst = false}) {
  String two(int n) => n.toString().padLeft(2, '0');
  final short = monthFirst ? '${two(day.month)}.${two(day.day)}' : '${two(day.day)}.${two(day.month)}';
  return year ? '$short.${day.year}' : short;
}

class AccountDetailScreen extends StatefulWidget {
  const AccountDetailScreen({super.key, required this.id, this.goalsSummary});
  final String id;

  /// Filled by the real M4 summary after its reviewed foundation is integrated.
  final Widget? goalsSummary;
  @override
  State<AccountDetailScreen> createState() => _AccountDetailScreenState();
}

class _AccountDetailScreenState extends State<AccountDetailScreen> {
  OrbitRouteUiState? _ui;
  late YearMonth _month;
  int _tab = 0;
  bool _chart = false;
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_ui != null) return;
    final s = LedgerScope.read(context).state;
    final a = s.accountById[widget.id];
    final ui = _ui = OrbitRouteUiState.maybeOf(context) ?? OrbitRouteUiState();
    final saved = ui.read<String>('account.month');
    _month = saved != null
        ? YearMonth.parse(saved)
        : a == null
        ? monthOf(LocalDate.today(), s.settings)
        : accountMonthOf(s, a, LocalDate.today());
    _tab = ui.read<int>('account.tab') ?? 0;
    _chart = ui.read<bool>('account.chart') ?? false;
    _save();
  }

  void _save() {
    _ui!.write('account.month', _month.toString());
    _ui!.write('account.tab', _tab);
    _ui!.write('account.chart', _chart);
  }

  void _change(VoidCallback action) => setState(() {
    action();
    _save();
  });
  void _shift(int delta) => _change(() => _month = _month.plusMonths(_tab == 1 ? delta * 12 : delta));

  @override
  Widget build(BuildContext context) {
    final s = LedgerScope.of(context).state;
    final nav = OrbitShell.of(context).nav;
    final a = s.accountById[widget.id];
    void back() => Navigator.of(context).maybePop();
    if (a == null) {
      return PageFrame(
        route: 'account/${widget.id}',
        ownsBar: false,
        child: Column(
          children: [
            OrbitTopBar(title: 'Account', back: true, onBack: back),
            const EmptyNote('Account not found.'),
          ],
        ),
      );
    }
    final period = switch (_tab) {
      0 => accountPeriod(s, a, _month),
      1 => Period(
        accountPeriod(s, a, YearMonth(_month.year, 1)).start,
        accountPeriod(s, a, YearMonth(_month.year + 1, 1)).start,
      ),
      _ => Period(LocalDate(1970, 1, 1), LocalDate.today().plusYears(50)),
    };
    final (deposit, withdrawal) = accountFlows(
      s.txs.where((t) => period.containsEpoch(t.date)),
      a.id,
    );
    final endBalance = balanceBefore(s.txs, a.id, period.endEpoch);
    final running = <String, int>{};
    var balance = 0;
    for (final tx in s.txs.reversed.where(
      (t) => t.accountId == a.id || t.toAccountId == a.id,
    )) {
      balance += tx.effectOn(a.id);
      running[tx.id] = balance;
    }
    final days = <LocalDate, List<Tx>>{};
    for (final tx in s.txs.where(
      (t) => (t.accountId == a.id || t.toAccountId == a.id) && period.containsEpoch(t.date),
    )) {
      days.putIfAbsent(LocalDate.fromEpochMs(tx.date), () => []).add(tx);
    }
    final dayKeys = days.keys.toList()..sort((a, b) => b.compareTo(a));
    final months = [for (var i = 5; i >= 0; i--) _month.minusMonths(i)];
    final monthPeriods = [
      for (var m = 12; m >= 1; m--)
        (
          transactionMonthLabels[m - 1],
          accountPeriod(s, a, YearMonth(_month.year, m)),
        ),
    ];
    final earliest = s.txs.where((t) => t.accountId == a.id || t.toAccountId == a.id).lastOrNull;
    final firstYear = earliest == null ? LocalDate.today().year : LocalDate.fromEpochMs(earliest.date).year;
    final yearPeriods = [
      for (var y = LocalDate.today().year; y >= firstYear; y--)
        (
          '$y',
          Period(
            accountPeriod(s, a, YearMonth(y, 1)).start,
            accountPeriod(s, a, YearMonth(y + 1, 1)).start,
          ),
        ),
    ];
    final today = LocalDate.today();
    final todayBalance = balanceBefore(s.txs, a.id, today.plusDays(1).startOfDayEpochMs);
    final currencySymbol =
        s.currencies.where((currency) => currency.code == a.currency).firstOrNull?.symbol ?? symbol(a.currency);
    final numbers =
        OrbitFormat.maybeOf(context)?.numbers ??
        OrbitNumberFormat(grouping: OrbitNumberFormat.defaultGroupingFor(s.mainCurrency));
    final trend = accountTrend(s, a, accountMonthOf(s, a, today));
    final chart = accountTrend(s, a, _month);
    final color = Theme.of(context).colorScheme.primary;
    final masked = AmountPrivacy.of(context);
    final store = LedgerScope.read(context);
    void openStatistics() => _change(() => _chart = !_chart);
    void openEdit() => unawaited(nav.push<void>('accountEdit/${Uri.encodeComponent(a.id)}'));
    void openOptions() => unawaited(
      showOrbitSheet<void>(
        context,
        title: 'Account options',
        builder: (sheet) => Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            OrbitListRow(
              headline: 'Edit account',
              leading: const Icon(Icons.edit_outlined),
              onTap: () {
                Navigator.pop(sheet);
                openEdit();
              },
            ),
            OrbitListRow(
              headline: _chart ? 'Account activity' : 'Account statistics',
              leading: const Icon(Icons.bar_chart_outlined),
              onTap: () {
                Navigator.pop(sheet);
                openStatistics();
              },
            ),
          ],
        ),
      ),
    );
    void setBalance() {
      // F2 corrects against the complete ledger, including saved future dates.
      final current = balanceBefore(s.txs, a.id, 9223372036854775807);
      final generation = store.stateGeneration;
      unawaited(
        showOrbitSheet<void>(
          context,
          title: 'Set balance',
          builder: (sheet) => _SetBalanceBody(
            current: current,
            includesFutureEntries: current != todayBalance,
            currency: CurrencyOption(a.currency, currencySymbol),
            numbers: numbers,
            save: (target) => store.setBalance(a.id, current, target, expectedDatasetGeneration: generation),
          ),
        ),
      );
    }

    Widget figure(String label, int minor, {MoneyTextTone tone = MoneyTextTone.neutral}) => OrbitListRow(
      headline: label,
      trailing: MoneyText(minor, currency: a.currency, currencySymbol: currencySymbol, format: numbers, tone: tone),
    );
    Widget transactionRow(Tx tx) {
      final category = tx.type == TxType.transfer ? 'Transfer' : s.categoryLabel(tx.categoryId);
      final originalCurrency = tx.type != TxType.transfer && tx.originalAmount != null ? tx.currency : null;
      final minor = originalCurrency == null
          ? tx.effectOn(a.id)
          : (tx.originalAmount!.abs() * 100).round() * (tx.effectOn(a.id) < 0 ? -1 : 1);
      final note = tx.note.trim();
      final subtitle = [
        'Balance ${masked.show(money(running[tx.id]!, a.currency))}',
        if (note.isNotEmpty) category,
        if (tx.type == TxType.transfer)
          '${s.accountById[tx.accountId]?.name ?? ''} → ${s.accountById[tx.toAccountId]?.name ?? ''}',
        if (s.settings.showDescription && tx.description.trim().isNotEmpty) tx.description,
        for (final tag in tx.tags.split(','))
          if (s.tagById[tag] case final label?) '#${label.name}',
      ].join(' · ');
      return TransactionRow(
        title: note.isEmpty ? category : note,
        subtitle: subtitle,
        minor: minor,
        currency: originalCurrency ?? a.currency,
        currencySymbol: originalCurrency == null ? currencySymbol : symbol(originalCurrency),
        format: numbers,
        tone: tx.type == TxType.transfer ? MoneyTextTone.transfer : null,
        onTap: () => unawaited(nav.openTx<void>(tx.id)),
      );
    }

    final activity = ListView(
      key: PageStorageKey('money.account.${_chart ? 'charts' : 'activity'}'),
      children: [
        OrbitSection(
          title: a.isCard ? 'Outstanding' : 'Balance today',
          children: [
            Padding(
              padding: const EdgeInsets.all(16),
              child: MoneyText(
                todayBalance,
                currency: a.currency,
                currencySymbol: currencySymbol,
                format: numbers,
                size: MoneyTextSize.display,
                alignment: AlignmentDirectional.centerStart,
              ),
            ),
            OrbitListRow(
              headline: 'Six-month trend',
              leading: const Icon(Icons.show_chart),
              chevron: true,
              onTap: openStatistics,
            ),
            if (!masked.hidden)
              Padding(
                padding: const EdgeInsets.only(right: 16, bottom: 8),
                child: IgnorePointer(
                  child: LineChart(
                    points: [for (final point in trend) ('', point.$2)],
                    color: color,
                    plotHeight: 40,
                    showValues: false,
                    currency: a.currency,
                  ),
                ),
              ),
          ],
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          child: Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              OrbitButton.primary(
                label: 'Add entry',
                icon: Icons.add,
                onPressed: () => unawaited(nav.newTx<void>(preset: 'acct:${a.id}')),
              ),
              OrbitButton.secondary(label: 'Set balance', onPressed: setBalance),
              if (a.isCard)
                OrbitButton.secondary(
                  label: 'Pay',
                  onPressed: () => unawaited(nav.newTx<void>(preset: 'pay:${a.id}')),
                ),
            ],
          ),
        ),
        if (widget.goalsSummary != null) widget.goalsSummary!,
        OrbitTabStrip(
          labels: const ['Daily', 'Monthly', 'Annually'],
          selected: _tab,
          onSelect: (tab) => _change(() => _tab = tab),
        ),
        PeriodBar(
          label: switch (_tab) {
            0 => '${transactionMonthLabels[_month.month - 1]} ${_month.year}',
            1 => '${_month.year}',
            _ => 'All',
          },
          onPrev: () => _shift(-1),
          onNext: () => _shift(1),
        ),
        OrbitSection(
          title: a.isCard ? 'Statement' : 'Period',
          children: [
            OrbitListRow(headline: '${_date(period.start, year: true)} to ${_date(period.endInclusive)}'),
            Row(
              children: [
                Expanded(child: figure('In', deposit, tone: MoneyTextTone.income)),
                Expanded(child: figure('Out', withdrawal, tone: MoneyTextTone.expense)),
              ],
            ),
            Row(
              children: [
                Expanded(child: figure('Net', deposit - withdrawal)),
                Expanded(child: figure('End balance', endBalance)),
              ],
            ),
          ],
        ),
        if (_chart) ...[
          LineChart(points: chart, color: color, plotHeight: 180, compactValues: false, currency: a.currency),
          IncomeExpenseBars(
            points: [
              for (final m in months)
                (() {
                  final (income, expense) = accountFlows(
                    s.txs.where((t) => accountPeriod(s, a, m).containsEpoch(t.date)),
                    a.id,
                  );
                  return (transactionMonthLabels[m.month - 1], income, expense);
                })(),
            ],
            plotHeight: 251,
            compactValues: false,
            currency: a.currency,
          ),
        ] else if (_tab == 0) ...[
          if (days.isEmpty) const EmptyNote('Nothing in this period.'),
          for (final day in dayKeys) ...[
            DayHeader(
              day: day,
              income: accountFlows(days[day]!, a.id).$1,
              expense: accountFlows(days[day]!, a.id).$2,
              currency: a.currency,
            ),
            for (final tx in days[day]!) transactionRow(tx),
          ],
        ] else
          _AccountPeriodList(
            s: s,
            account: a,
            periods: _tab == 1 ? monthPeriods : yearPeriods,
            onPick: (index) => _change(() {
              _month = _tab == 1 ? YearMonth(_month.year, 12 - index) : YearMonth(LocalDate.today().year - index, 1);
              _tab = _tab == 1 ? 0 : 1;
            }),
          ),
      ],
    );
    return PageFrame(
      route: 'account/${a.id}',
      child: Column(
        children: [
          OrbitHeader(
            title: a.name,
            leading: OrbitLeading.back,
            actions: [OrbitHeaderAction(icon: Icons.more_vert, label: 'Account options', onPressed: openOptions)],
          ),
          Expanded(
            child: SwipePeriod(
              enabled: !_chart && _tab == 0 && s.settings.swipeChangesPeriod,
              onPrev: () => _shift(-1),
              onNext: () => _shift(1),
              child: activity,
            ),
          ),
        ],
      ),
    );
  }
}

/// Six statement or ledger month-end balances, also used by the expanded statistics view.
List<(String, int)> accountTrend(LedgerView ledger, Account account, YearMonth month) => [
  for (var offset = 5; offset >= 0; offset--)
    (
      transactionMonthLabels[month.minusMonths(offset).month - 1],
      balanceBefore(ledger.txs, account.id, accountPeriod(ledger, account, month.minusMonths(offset)).endEpoch),
    ),
];

class _SetBalanceBody extends StatefulWidget {
  const _SetBalanceBody({
    required this.current,
    required this.includesFutureEntries,
    required this.currency,
    required this.numbers,
    required this.save,
  });

  final int current;
  final bool includesFutureEntries;
  final CurrencyOption currency;
  final OrbitNumberFormat numbers;
  final Future<void> Function(int) save;

  @override
  State<_SetBalanceBody> createState() => _SetBalanceBodyState();
}

class _SetBalanceBodyState extends State<_SetBalanceBody> {
  late final controller = AmountController(initialMinor: widget.current);
  bool saving = false;

  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  Future<void> _save(int target) async {
    setState(() => saving = true);
    await widget.save(target);
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final target = controller.valueMinor;
    final difference = target == null ? null : BigInt.from(target) - BigInt.from(widget.current);
    final valid = difference != null && difference.abs() <= BigInt.from(9223372036854775807);
    Widget value(int minor) => MoneyText(
      minor,
      currency: widget.currency.code,
      currencySymbol: widget.currency.symbol,
      format: widget.numbers,
    );
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        spacing: 8,
        children: [
          OrbitListRow(
            headline: 'Recorded balance',
            supporting: widget.includesFutureEntries ? 'Includes future-dated entries' : null,
            trailing: value(widget.current),
          ),
          AmountEditorReveal(
            child: Theme(
              data: Theme.of(context).copyWith(
                inputDecorationTheme: Theme.of(context).inputDecorationTheme.copyWith(
                  constraints: const BoxConstraints(minHeight: OrbitDimensions.touchTarget),
                ),
              ),
              child: MoneyField(
                controller: controller,
                label: 'New balance',
                currency: widget.currency,
                format: widget.numbers,
                allowNegative: true,
                onChanged: (_) => setState(() {}),
              ),
            ),
          ),
          if (valid)
            OrbitListRow(headline: 'Difference recorded', trailing: value(difference.toInt()))
          else if (difference != null)
            const ValidationMessage('Balance exceeds supported range.'),
          OrbitButton.primary(
            label: saving ? 'Saving…' : 'Set balance',
            onPressed: saving || !valid ? null : () => unawaited(_save(target!)),
          ),
        ],
      ),
    );
  }
}

class _AccountPeriodList extends StatelessWidget {
  const _AccountPeriodList({
    required this.s,
    required this.account,
    required this.periods,
    required this.onPick,
  });
  final LedgerView s;
  final Account account;
  final List<(String, Period)> periods;
  final ValueChanged<int> onPick;
  @override
  Widget build(BuildContext context) => Column(
    key: ValueKey('account.periods:${periods.firstOrNull?.$1}'),
    children: [
      for (final (index, row) in periods.indexed)
        Builder(
          builder: (context) {
            final (deposit, withdrawal) = accountFlows(
              s.txs.where((t) => row.$2.containsEpoch(t.date)),
              account.id,
            );
            String show(int n) => AmountPrivacy.of(context).show(money(n, account.currency));
            return Column(
              children: [
                const Divider(height: 1),
                InkWell(
                  key: ValueKey('period:${row.$1}'),
                  onTap: () => onPick(index),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 12,
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                row.$1,
                                style: Theme.of(context).textTheme.titleSmall,
                              ),
                              Text(
                                '${_date(row.$2.start, monthFirst: true)} ~ ${_date(row.$2.endInclusive, monthFirst: true)}',
                                style: Theme.of(context).textTheme.bodySmall
                                    ?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
                              ),
                            ],
                          ),
                        ),
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            Text(
                              show(deposit),
                              style: Theme.of(context).textTheme.bodySmall
                                  ?.copyWith(color: OrbitTokens.of(context).income),
                            ),
                            Text(
                              show(withdrawal),
                              style: Theme.of(context).textTheme.bodySmall
                                  ?.copyWith(color: OrbitTokens.of(context).expense),
                            ),
                          ],
                        ),
                        Padding(
                          padding: const EdgeInsets.only(left: 16),
                          child: Text(
                            show(deposit - withdrawal),
                            style: const TextStyle(fontWeight: FontWeight.w600),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      const SizedBox(height: 96),
    ],
  );
}

class TotalStatsScreen extends StatefulWidget {
  const TotalStatsScreen({super.key});
  @override
  State<TotalStatsScreen> createState() => _TotalStatsScreenState();
}

class _TotalStatsScreenState extends State<TotalStatsScreen> {
  OrbitRouteUiState? _ui;
  late YearMonth _month;
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_ui != null) return;
    final ui = _ui = OrbitRouteUiState.maybeOf(context) ?? OrbitRouteUiState();
    final saved = ui.read<String>('totalstats.month');
    _month = saved == null
        ? monthOf(LocalDate.today(), LedgerScope.read(context).state.settings)
        : YearMonth.parse(saved);
    ui.write('totalstats.month', _month.toString());
  }

  void _shift(int delta) => setState(() {
    _month = _month.plusMonths(delta);
    _ui!.write('totalstats.month', _month.toString());
  });
  @override
  Widget build(BuildContext context) {
    final s = LedgerScope.of(context).state;
    final months = [for (var i = 5; i >= 0; i--) _month.minusMonths(i)];
    final worth = [
      for (final m in months)
        (() {
          final balances = balancesBeforeEpoch(
            s.txs,
            monthPeriod(m, s.settings).endEpoch,
          );
          final total = s.liveAccounts
              .where((a) => a.includeInTotals)
              .fold(0, (n, a) => n + s.toMain(balances[a.id] ?? 0, a.id));
          return (transactionMonthLabels[m.month - 1], total);
        })(),
    ];
    return PageFrame(
      route: 'totalstats',
      child: Column(
        children: [
          OrbitTopBar(
            title: 'Total Stats',
            actions: [
              PeriodBar(
                label: '${transactionMonthLabels[_month.month - 1]} ${_month.year}',
                onPrev: () => _shift(-1),
                onNext: () => _shift(1),
              ),
            ],
          ),
          Expanded(
            child: ListView(
              key: const PageStorageKey('money.totalstats'),
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(21, 15, 0, 15),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Balance',
                        style: Theme.of(context).textTheme.bodySmall
                            ?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
                      ),
                      Text(
                        AmountPrivacy.of(context).show(money(worth.last.$2, s.mainCurrency)),
                        style: const TextStyle(fontSize: 24, height: 32 / 24),
                      ),
                    ],
                  ),
                ),
                LineChart(
                  points: worth,
                  color: OrbitTokens.of(context).income,
                  plotHeight: 160,
                  compactValues: false,
                  labelGap: 13,
                  currency: s.mainCurrency,
                ),
                const SizedBox(height: 13),
                IncomeExpenseBars(
                  points: [
                    for (final m in months)
                      (() {
                        final (income, expense) = s.sums(
                          s.inPeriod(monthPeriod(m, s.settings)),
                        );
                        return (
                          transactionMonthLabels[m.month - 1],
                          income,
                          expense,
                        );
                      })(),
                  ],
                  plotHeight: 301,
                  compactValues: false,
                  labelGap: 13,
                  currency: s.mainCurrency,
                ),
                const RouteHelpLink(topic: 'Stats'),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
