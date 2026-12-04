import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:orbit/core/design_system/charts.dart';
import 'package:orbit/core/design_system/components.dart';
import 'package:orbit/core/design_system/display/orbit_list_row.dart';
import 'package:orbit/core/design_system/layout/orbit_section.dart';
import 'package:orbit/core/design_system/page_frame.dart';
import 'package:orbit/core/routing/navigation.dart';
import 'package:orbit/core/theme/theme.dart';
import 'package:orbit/core/utils/dates.dart';
import 'package:orbit/features/search/data/saved_search.dart';
import 'package:orbit/features/search/presentation/saved_search_widgets.dart';
import 'package:orbit/features/search/presentation/search_controller.dart';
import 'package:orbit/features/transactions/transactions.dart' show transactionMonthLabels;
import 'package:orbit/shared/ledger/data/ledger_store.dart';
import 'package:orbit/shared/ledger/domain/ledger_view.dart';
import 'package:orbit/shared/ledger/domain/models.dart';
import 'package:orbit/shared/ledger/domain/money.dart';
import 'package:orbit/shared/ledger/domain/periods.dart';
import 'package:orbit/shared/ledger/domain/transaction_query.dart';
import 'package:orbit/shared/ledger/presentation/ledger_scope.dart';

/// "1 account · 2 categories" for selection summaries.
String selectionCount(int accounts, int categories) =>
    '${countOf(accounts, 'account')} · ${countOf(categories, 'category', 'categories')}';

/// Pick income categories, expense categories, or accounts. Each line shows
/// this month's amounts; the rings show what share of income and expense the selection covers.
/// The selection is the shared [LedgerStore.filter]; tab and preview month are per-route state.
class FilterScreen extends StatefulWidget {
  const FilterScreen({super.key, required this.month});

  /// `yyyy-MM` route parameter.
  final String month;
  @override
  State<FilterScreen> createState() => _FilterScreenState();
}

class _FilterScreenState extends State<FilterScreen> {
  OrbitRouteUiState? _ui;
  late YearMonth _month;
  int _tab = 2;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_ui != null) return;
    final ui = _ui = OrbitRouteUiState.maybeOf(context) ?? OrbitRouteUiState();
    YearMonth initial;
    try {
      initial = YearMonth.parse(widget.month);
    } catch (_) {
      final today = LocalDate.today();
      initial = YearMonth(today.year, today.month);
    }
    final saved = ui.read<String>('filter.month');
    _month = saved == null ? initial : YearMonth.parse(saved);
    _tab = ui.read<int>('filter.tab') ?? 2;
    _remember();
  }

  void _remember() {
    _ui!.write('filter.month', _month.toString());
    _ui!.write('filter.tab', _tab);
  }

  void _shift(int delta) => setState(() {
    _month = _month.plusMonths(delta);
    _remember();
  });

  @override
  Widget build(BuildContext context) {
    final tokens = OrbitTokens.of(context);
    final store = LedgerScope.of(context);
    final s = store.state;
    final nav = OrbitShell.of(context).nav;
    return ValueListenableBuilder<TxFilter>(
      valueListenable: store.filter,
      builder: (context, f, _) {
        final txs = s.inPeriod(monthPeriod(_month, s.settings));
        final (inc, exp) = s.sums(txs);
        final query = TransactionQuery(
          accounts: f.accounts,
          categories: f.categories,
          selectionMode: SelectionMode.anyAccountOrCategory,
        );
        final queryContext = searchContext(s);
        final (sInc, sExp) = f.active ? s.sums(txs.where((t) => f.matches(t, s))) : (0, 0);
        void set(TxFilter next) => store.filter.value = next;
        Set<String> toggle(Set<String> ids, String id) => ids.contains(id) ? ({...ids}..remove(id)) : {...ids, id};
        final privacy = AmountPrivacy.of(context);
        return PageFrame(
          route: 'filter',
          child: Column(
            children: [
              OrbitTopBar(
                title: '',
                titleContent: PeriodBar(
                  label: '${transactionMonthLabels[_month.month - 1]} ${_month.year}',
                  onPrev: () => _shift(-1),
                  onNext: () => _shift(1),
                ),
                actions: [
                  OrbitIconButton(
                    icon: Icons.close,
                    description: 'Close filter',
                    onClick: () => Navigator.of(context).maybePop(),
                  ),
                ],
              ),
              Expanded(
                // One scroll view so the rings and tabs never squeeze the list at large fonts.
                child: ListView(
                  key: const PageStorageKey('filter.list'),
                  children: [
                    OrbitSection(
                      title: 'Filter options',
                      children: [
                        SavedSearchActions(
                          query: query,
                          issues: TransactionQueryEvaluator.validate(query, queryContext),
                          queryContext: queryContext,
                          onLoad: (q) => nav.push<void>(
                            Uri(
                              path: 'search',
                              queryParameters: {'q': SavedSearchCodec.encode(q)},
                            ).toString(),
                          ),
                        ),
                        if (f.active)
                          OrbitListRow(
                            headline: 'Clear selection',
                            supporting: selectionCount(f.accounts.length, f.categories.length),
                            leading: const Icon(Icons.clear_all),
                            onTap: () => set(const TxFilter()),
                          ),
                        const RouteHelpLink(topic: 'filters and search'),
                      ],
                    ),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: OrbitSpacing.gutter),
                      child: Text(
                        'Preview entries in any selected account or category for this month.',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(10, 7, 10, 0),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(
                            child: _Ring(
                              label: 'Income',
                              share: inc > 0 ? sInc / inc : 0,
                              color: tokens.income,
                              total: money(inc, s.mainCurrency),
                            ),
                          ),
                          Expanded(
                            child: _Ring(
                              label: 'Expenses',
                              share: exp > 0 ? sExp / exp : 0,
                              color: tokens.expense,
                              total: money(exp, s.mainCurrency),
                            ),
                          ),
                          Expanded(
                            child: ConstrainedBox(
                              constraints: const BoxConstraints(minHeight: 138),
                              child: Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  const Text(
                                    'Total',
                                    style: TextStyle(
                                      fontSize: 12,
                                      height: 16 / 12,
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    privacy.show(
                                      money(inc - exp, s.mainCurrency),
                                    ),
                                    textAlign: TextAlign.center,
                                    style: const TextStyle(
                                      fontSize: 14,
                                      height: 19 / 14,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 16),
                    OrbitTabStrip(
                      labels: const ['INCOME', 'EXPENSES', 'ACCOUNT'],
                      selected: _tab,
                      labelHeight: 45,
                      onSelect: (tab) => setState(() {
                        _tab = tab;
                        _remember();
                      }),
                    ),
                    if (_tab < 2)
                      ..._categoryLines(s, txs, f, set, toggle)
                    else
                      ..._accountLines(s, txs, f, set, toggle),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  List<Widget> _categoryLines(
    LedgerView s,
    List<Tx> txs,
    TxFilter f,
    void Function(TxFilter) set,
    Set<String> Function(Set<String>, String) toggle,
  ) {
    final type = _tab == 0 ? TxType.income : TxType.expense;
    final totals = <String, int>{};
    for (final t in txs.where((t) => t.type == type && !t.isOpeningBalance)) {
      final key = s.topCategory(t.categoryId)?.id ?? 'none:$type';
      totals[key] = (totals[key] ?? 0) + s.toMain(t.amount, t.accountId);
    }
    final keys = [
      for (final c in s.categories)
        if (!c.isSystem && c.type == type && c.parentId == null && (!c.archived || totals.containsKey(c.id)))
          (c.id, c.name),
      ('none:$type', LedgerView.modifiedBal),
    ];
    final ids = {for (final (id, _) in keys) id};
    final all = ids.every(f.categories.contains);
    return [
      _FilterLine(
        name: 'All',
        checked: all,
        header: true,
        onTap: () => set(
          TxFilter(
            accounts: f.accounts,
            categories: all ? f.categories.difference(ids) : {...f.categories, ...ids},
          ),
        ),
      ),
      for (final (id, name) in keys)
        _FilterLine(
          key: ValueKey(id),
          name: name,
          checked: f.categories.contains(id),
          right1: totals[id] == null ? null : money(totals[id]!, s.mainCurrency),
          expense: type == TxType.expense,
          onTap: () => set(
            TxFilter(
              accounts: f.accounts,
              categories: toggle(f.categories, id),
            ),
          ),
        ),
    ];
  }

  List<Widget> _accountLines(
    LedgerView s,
    List<Tx> txs,
    TxFilter f,
    void Function(TxFilter) set,
    Set<String> Function(Set<String>, String) toggle,
  ) {
    final live = s.liveAccounts;
    final all = live.every((a) => f.accounts.contains(a.id));
    return [
      _FilterLine(
        name: 'All',
        checked: all,
        header: true,
        right1: 'Income\nTransfer-In',
        right2: 'Expenses\nTransfer-Out',
        onTap: () => set(
          TxFilter(
            categories: f.categories,
            accounts: all ? const {} : {for (final a in live) a.id},
          ),
        ),
      ),
      for (final g in s.groups)
        ...() {
          final list = live.where((a) => a.groupId == g.id && !a.hidden).toList();
          if (list.isEmpty) return const <Widget>[];
          return [
            Container(
              key: ValueKey('g${g.id}'),
              width: double.infinity,
              constraints: const BoxConstraints(minHeight: 44),
              color: Theme.of(context).colorScheme.surfaceContainerHigh,
              padding: const EdgeInsets.fromLTRB(21, 18, 16, 4),
              child: Text(
                g.name,
                style: Theme.of(context).textTheme.bodyMedium
                    ?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
              ),
            ),
            for (final a in list)
              () {
                var i = 0, e = 0, ti = 0, to = 0;
                for (final t in txs) {
                  final v = t.effectOn(a.id);
                  if (v == 0) continue;
                  switch (t.type) {
                    case TxType.income:
                      i += v;
                    case TxType.expense:
                      e -= v;
                    default:
                      if (v > 0) {
                        ti += v;
                      } else {
                        to -= v;
                      }
                  }
                }
                return _FilterLine(
                  key: ValueKey(a.id),
                  name: a.name,
                  checked: f.accounts.contains(a.id),
                  right1: i + ti != 0 ? '${money(i, a.currency)}\n${money(ti, a.currency)}' : null,
                  right2: e + to != 0 ? '${money(e, a.currency)}\n${money(to, a.currency)}' : null,
                  onTap: () => set(
                    TxFilter(
                      categories: f.categories,
                      accounts: toggle(f.accounts, a.id),
                    ),
                  ),
                );
              }(),
          ];
        }(),
    ];
  }
}

class _Ring extends StatelessWidget {
  const _Ring({
    required this.label,
    required this.share,
    required this.color,
    required this.total,
  });
  final String label, total;
  final double share;
  final Color color;
  @override
  Widget build(BuildContext context) => Column(
    children: [
      Text(label, style: const TextStyle(fontSize: 14, height: 19 / 14)),
      // The ring and its share are filtered/total amounts too.
      PrivateFinancialChart(
        height: 95,
        child: SizedBox(
          height: 95,
          child: Stack(
            alignment: Alignment.center,
            children: [
              CustomPaint(
                size: const Size.square(95),
                painter: _RingPainter(share.clamp(0.0, 1.0), color),
              ),
              Text(
                '${(share * 100).toInt()}%',
                style: const TextStyle(fontSize: 16, height: 22 / 16),
              ),
            ],
          ),
        ),
      ),
      const SizedBox(height: 5),
      Text(
        AmountPrivacy.of(context).show(total),
        textAlign: TextAlign.center,
        style: const TextStyle(fontSize: 14, height: 19 / 14),
      ),
    ],
  );
}

class _RingPainter extends CustomPainter {
  _RingPainter(this.share, this.color);
  final double share;
  final Color color;
  @override
  void paint(Canvas canvas, Size size) {
    const st = 4.0;
    final rect = Rect.fromLTWH(
      st / 2,
      st / 2,
      size.width - st,
      size.height - st,
    );
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = st;
    canvas.drawArc(
      rect,
      0,
      2 * math.pi,
      false,
      paint..color = color.withValues(alpha: 0.25),
    );
    canvas.drawArc(
      rect,
      -math.pi / 2,
      2 * math.pi * share,
      false,
      paint..color = color,
    );
  }

  @override
  bool shouldRepaint(_RingPainter old) => old.share != share || old.color != color;
}

class _FilterLine extends StatelessWidget {
  const _FilterLine({
    super.key,
    required this.name,
    required this.checked,
    required this.onTap,
    this.right1,
    this.right2,
    this.expense = false,
    this.header = false,
  });
  final String name;
  final bool checked, header;
  final String? right1, right2;
  final bool expense;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) {
    final privacy = AmountPrivacy.of(context);
    final theme = Theme.of(context);
    final tokens = OrbitTokens.of(context);
    Widget amount(String text, Color tint) => SizedBox(
      width: 93,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final line in (header ? text : privacy.show(text)).split('\n'))
            FittedBox(
              alignment: AlignmentDirectional.centerEnd,
              fit: BoxFit.scaleDown,
              child: Text(
                line,
                maxLines: 1,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: header ? theme.colorScheme.onSurfaceVariant : tint,
                ),
              ),
            ),
        ],
      ),
    );
    return Semantics(
      checked: checked,
      child: InkWell(
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: OrbitDimensions.touchTarget),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(21, 4, 16, 4),
            child: Row(
              children: [
                ExcludeSemantics(
                  child: IgnorePointer(
                    child: SizedBox.square(
                      dimension: 22,
                      child: Checkbox(
                        value: checked,
                        onChanged: (_) => onTap(),
                        materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        visualDensity: VisualDensity.compact,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 15),
                Expanded(
                  child: Text(
                    name,
                    style: const TextStyle(fontSize: 14, height: 19 / 14),
                  ),
                ),
                if (right1 != null) amount(right1!, expense ? tokens.expense : tokens.income),
                if (right2 != null) amount(right2!, tokens.expense),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
