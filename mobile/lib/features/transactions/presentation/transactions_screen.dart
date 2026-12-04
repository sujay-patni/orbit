import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:orbit/core/design_system/components.dart';
import 'package:orbit/core/design_system/page_frame.dart';
import 'package:orbit/core/platform/orbit_platform.dart';
import 'package:orbit/core/routing/navigation.dart';
import 'package:orbit/core/utils/dates.dart';
import 'package:orbit/features/onboarding/onboarding.dart' show sampleUnavailable;
import 'package:orbit/features/transactions/presentation/memo_screen.dart';
import 'package:orbit/features/transactions/presentation/transaction_calendar.dart';
import 'package:orbit/features/transactions/presentation/transaction_lists.dart';
import 'package:orbit/features/transactions/presentation/transaction_monthly.dart';
import 'package:orbit/features/transactions/presentation/transaction_total.dart';
import 'package:orbit/shared/ledger/data/ledger_store.dart';
import 'package:orbit/shared/ledger/domain/models.dart';
import 'package:orbit/shared/ledger/domain/money.dart';
import 'package:orbit/shared/ledger/domain/periods.dart';
import 'package:orbit/shared/ledger/presentation/ledger_scope.dart';

class TransactionsScreen extends StatefulWidget {
  const TransactionsScreen({super.key});
  @override
  State<TransactionsScreen> createState() => _TransactionsScreenState();
}

class _TransactionsScreenState extends State<TransactionsScreen> {
  late LedgerStore _store;
  late YearMonth _month;
  int _tab = 0;
  bool _initialized = false;
  late OrbitRouteUiState _ui;
  Set<String> _selected = {};

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _store = LedgerScope.read(context);
    if (!_initialized) {
      _initialized = true;
      _ui = OrbitRouteUiState.maybeOf(context) ?? OrbitRouteUiState();
      final savedMonth = _ui.read<String>('txs.month');
      _month = savedMonth == null ? monthOf(LocalDate.today(), _store.state.settings) : YearMonth.parse(savedMonth);
      _tab = _ui.read<int>('txs.tab') ?? (_store.state.settings.startInCalendar ? 1 : 0);
      _saveUi();
    }
  }

  void _saveUi() {
    _ui.write('txs.month', _month.toString());
    _ui.write('txs.tab', _tab);
  }

  void _select(Set<String> selected) {
    setState(() => _selected = selected);
    _store.transactionSelection.value = selected.isNotEmpty;
  }

  void _toggle(String id) => _select(
    _selected.contains(id) ? ({..._selected}..remove(id)) : {..._selected, id},
  );
  void _shift(int delta) => setState(() {
    _month = _month.plusMonths(_tab == 2 ? delta * 12 : delta);
    _saveUi();
  });

  @override
  void dispose() {
    _store.transactionSelection.value = false;
    super.dispose();
  }

  Future<void> _pickMonth() async {
    final picked = await showDialog<YearMonth>(
      context: context,
      builder: (c) => TransactionMonthPicker(
        current: _month,
        thisMonth: monthOf(LocalDate.today(), _store.state.settings),
      ),
    );
    if (mounted && picked != null) {
      setState(() {
        _month = picked;
        _saveUi();
      });
    }
  }

  Future<void> _bulk(String action) async {
    List<Tx> rows() => _store.state.txs.where((t) => _selected.contains(t.id)).toList();
    switch (action) {
      case 'date':
        final date = await showOrbitDatePicker(
          context,
          rows().isEmpty ? LocalDate.today() : LocalDate.fromEpochMs(rows().first.date),
        );
        if (!mounted || date == null) return;
        await _store.updateTxs([
          for (final t in rows()) t.copyWith(date: _replaceDay(t.date, date)),
        ]);
      case 'category':
        final id = await _pickId('Category for all', () {
          final s = _store.state;
          final type = rows().where((t) => t.type != TxType.transfer).firstOrNull?.type ?? TxType.expense;
          return [
            for (final c in s.pickableCategories(type)) (c.id, s.categoryLabel(c.id)),
          ];
        });
        if (!mounted || id == null) return;
        final category = _store.state.categoryById[id];
        if (category != null && !category.archived) {
          await _store.updateTxs([
            for (final t in rows().where(
              (t) => t.type != TxType.transfer && t.type == category.type && !SystemCategories.contains(t.categoryId),
            ))
              t.copyWith(categoryId: id),
          ]);
        }
      case 'account':
        final id = await _pickId(
          'Account for all',
          () => [
            for (final a in _store.state.liveAccounts.where((a) => !a.hidden)) (a.id, a.name),
          ],
        );
        if (!mounted || id == null) return;
        if (_store.state.liveAccounts.any((a) => a.id == id && !a.hidden)) {
          await _store.updateTxs([
            for (final t in rows()) t.copyWith(accountId: id),
          ]);
        }
      case 'note':
        var text = '';
        final value = await showDialog<String>(
          context: context,
          builder: (c) => AlertDialog(
            title: const Text('Note for all'),
            content: TextField(
              onChanged: (value) => text = value,
              maxLines: 1,
              decoration: const InputDecoration(border: OutlineInputBorder()),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(c),
                child: const Text('Cancel'),
              ),
              TextButton(
                onPressed: () => Navigator.pop(c, text.trim()),
                child: const Text('Save'),
              ),
            ],
          ),
        );
        if (!mounted || value == null) return;
        await _store.updateTxs([
          for (final t in rows()) t.copyWith(note: value),
        ]);
    }
    if (mounted) _select({});
  }

  int _replaceDay(int millis, LocalDate day) {
    final d = DateTime.fromMillisecondsSinceEpoch(millis);
    return DateTime(
      day.year,
      day.month,
      day.day,
      d.hour,
      d.minute,
      d.second,
      d.millisecond,
    ).millisecondsSinceEpoch;
  }

  Future<String?> _pickId(
    String title,
    List<(String, String)> Function() values,
  ) => showDialog<String>(
    context: context,
    builder: (c) => ListenableBuilder(
      listenable: _store,
      builder: (c, _) => AlertDialog(
        title: Text(title),
        content: SizedBox(
          width: double.maxFinite,
          child: ListView(
            shrinkWrap: true,
            children: [
              for (final (id, label) in values()) ListTile(title: Text(label), onTap: () => Navigator.pop(c, id)),
            ],
          ),
        ),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final s = LedgerScope.of(context).state;
    return ValueListenableBuilder<TxFilter>(
      valueListenable: _store.filter,
      builder: (context, filter, _) {
        // Applying a filter from another route returns Total/Note to Daily, exactly as LaunchedEffect.
        if (filter.active && _tab > 2) {
          _tab = 0;
          _saveUi();
        }
        final selecting = _selected.isNotEmpty;
        final period = _tab == 2 ? yearPeriod(_month.year, s.settings) : monthPeriod(_month, s.settings);
        final inPeriod = s.txs.where((t) => period.containsEpoch(t.date) && filter.matches(t, s)).toList();
        final carry = _tab == 2 || filter.active ? 0 : s.carryOverBefore(period);
        final (income, expense) = s.sums(inPeriod);
        final nav = OrbitShell.of(context).nav;
        void memo(String? id) => nav.push<void>('memo/${id ?? 'new'}');
        void open(String id) => nav.openTx<void>(id);
        void newTx(String? preset) => nav.newTx<void>(preset: preset);
        void filterPage() => nav.push<void>('filter/$_month');
        Widget view = switch (_tab) {
          0 => DailyTransactionList(
            s: s,
            txs: inPeriod,
            upcoming: filter.active ? [] : s.upcomingIn(period),
            selected: _selected,
            onOpen: open,
            onToggle: _toggle,
            carry: carry,
            carryDay: period.start,
            memos: filter.active ? [] : s.memos.where((m) => period.containsEpoch(m.date)).toList(),
            onMemo: memo,
            onNewOnDay: (day) => newTx('day:${day.epochDay}'),
            onRepeats: () => nav.push<void>('repeats'),
          ),
          1 => CalendarTransactionView(
            s: s,
            period: period,
            txs: s.txs.where((t) => filter.matches(t, s)).toList(),
            carry: carry,
            onOpen: open,
            onNew: newTx,
            onMemo: memo,
          ),
          2 => MonthlyTransactionList(
            s: s,
            year: _month.year,
            pool: s.txs.where((t) => filter.matches(t, s)).toList(),
            onPick: (month) => setState(() {
              _month = month;
              _tab = 0;
              _saveUi();
            }),
          ),
          3 => TransactionTotalView(
            s: s,
            month: _month,
            onBudgets: () => nav.push<void>('budgets'),
            onBudget: (id) => nav.push<void>('budget/$id/$_month'),
            onExport: (name, csv) async {
              if (LedgerScope.read(context).runtime.sampleMode) throw StateError(sampleUnavailable);
              return OrbitPlatform.createDocument(name, Uint8List.fromList(utf8.encode(csv)), mimeType: 'text/csv');
            },
          ),
          _ => MemoList(
            memos: s.memos.where((m) => period.containsEpoch(m.date)).toList(),
            onOpen: memo,
          ),
        };
        view = SwipePeriod(
          enabled: s.settings.swipeChangesPeriod,
          onPrev: () => _shift(-1),
          onNext: () => _shift(1),
          child: view,
        );
        final help = OrbitShell.helpActionOf(context);
        return PageFrame(
          route: 'txs',
          ownsBar: selecting ? false : null,
          onBack: selecting ? () => _select({}) : null,
          child: Stack(
            children: [
              Column(
                children: [
                  OrbitTopBar(
                    title: selecting ? 'Edit' : '',
                    back: selecting,
                    onBack: selecting ? () => _select({}) : null,
                    titleContent: selecting
                        ? null
                        : PeriodBar(
                            label: _tab == 2
                                ? '${_month.year}'
                                : '${transactionMonthLabels[_month.month - 1]} ${_month.year}',
                            onPrev: () => _shift(-1),
                            onNext: () => _shift(1),
                            onTitle: _tab == 2 ? null : _pickMonth,
                          ),
                    actions: selecting
                        ? [
                            IconButton(
                              tooltip: 'Delete selected',
                              icon: const Icon(Icons.delete_outline),
                              onPressed: () async {
                                if (await confirmDelete(
                                  context,
                                  message: 'Delete ${countOf(_selected.length, 'transaction')}?',
                                )) {
                                  await _store.deleteTxs(_selected);
                                  if (mounted) _select({});
                                }
                              },
                            ),
                            PopupMenuButton<String>(
                              tooltip: 'Edit selected',
                              icon: const Icon(Icons.more_vert),
                              onSelected: _bulk,
                              itemBuilder: (c) => const [
                                PopupMenuItem(
                                  value: 'date',
                                  child: Text('Edit All Dates'),
                                ),
                                PopupMenuItem(
                                  value: 'category',
                                  child: Text('Edit All Categories'),
                                ),
                                PopupMenuItem(
                                  value: 'account',
                                  child: Text('Edit All Assets'),
                                ),
                                PopupMenuItem(
                                  value: 'note',
                                  child: Text('Edit All Notes'),
                                ),
                              ],
                            ),
                          ]
                        : [
                            // F9 r4 D-r4-1: Help never takes a direct slot. Bookmarks moves into
                            // More options with Help; the Note tab opens the memos article.
                            if (!filter.active || help != null)
                              PopupMenuButton<String>(
                                tooltip: 'More options',
                                icon: const Icon(Icons.more_vert),
                                onSelected: (value) {
                                  if (value == 'bookmarks') {
                                    nav.push<void>('bookmarks');
                                  } else if (_tab == 4) {
                                    nav.push<void>('help/money-memos');
                                  } else {
                                    help?.onPressed?.call();
                                  }
                                },
                                itemBuilder: (_) => [
                                  if (!filter.active) const PopupMenuItem(value: 'bookmarks', child: Text('Bookmarks')),
                                  if (help != null) const PopupMenuItem(value: 'help', child: Text('Help')),
                                ],
                              ),
                            if (!filter.active)
                              IconButton(
                                tooltip: 'Search',
                                icon: const Icon(Icons.search),
                                onPressed: () => nav.push<void>('search'),
                              ),
                            IconButton(
                              tooltip: filter.active ? 'Clear filter' : 'Filter',
                              icon: Icon(
                                filter.active ? Icons.close : Icons.filter_list,
                              ),
                              onPressed: () {
                                if (filter.active) {
                                  _store.filter.value = const TxFilter();
                                } else {
                                  filterPage();
                                }
                              },
                            ),
                          ],
                  ),
                  if (filter.active && !selecting)
                    Row(
                      children: [
                        Expanded(
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 16),
                            child: Text(
                              'Accounts OR categories · ${countOf(filter.accounts.length, 'account')} · ${countOf(filter.categories.length, 'category', 'categories')}',
                              style: Theme.of(context).textTheme.bodySmall,
                            ),
                          ),
                        ),
                        TextButton(
                          onPressed: filterPage,
                          child: const Text('Edit filter'),
                        ),
                      ],
                    ),
                  if (selecting)
                    SizedBox(
                      height: 40,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(
                                '${_selected.length}(s) selected',
                                style: const TextStyle(
                                  fontSize: 14,
                                  height: 19 / 14,
                                ),
                              ),
                            ),
                            Builder(
                              builder: (c) {
                                final (i, e) = s.sums(
                                  s.txs.where((t) => _selected.contains(t.id)),
                                );
                                return Text(
                                  AmountPrivacy.of(c).show(money(i - e, s.mainCurrency)),
                                  style: const TextStyle(
                                    fontSize: 14,
                                    height: 19 / 14,
                                  ),
                                );
                              },
                            ),
                          ],
                        ),
                      ),
                    )
                  else
                    OrbitTabStrip(
                      labels: filter.active
                          ? const ['Daily', 'Calendar', 'Monthly']
                          : const [
                              'Daily',
                              'Calendar',
                              'Monthly',
                              'Total',
                              'Note',
                            ],
                      weights: filter.active ? null : const [62, 87, 82, 63, 61],
                      selected: _tab,
                      onSelect: (tab) {
                        setState(() {
                          _tab = tab;
                          _saveUi();
                        });
                        _select({});
                      },
                    ),
                  if (_tab != 4)
                    SummaryStrip(
                      income: income + (carry > 0 ? carry : 0),
                      expense: expense + (carry < 0 ? -carry : 0),
                      currency: s.mainCurrency,
                    ),
                  if (!selecting) const BackupReminderRow(),
                  // F9 L6: the top bar already took the status-bar inset; without this the list adds it again
                  // as an empty band above the first day.
                  Expanded(
                    child: MediaQuery.removePadding(
                      context: context,
                      removeTop: true,
                      child: view,
                    ),
                  ),
                ],
              ),
              if (!selecting)
                Positioned(
                  right: 16,
                  bottom: 12,
                  child: Row(
                    children: [
                      if (_tab == 0) ...[
                        FloatingActionButton(
                          heroTag: 'tx-note',
                          tooltip: 'Add note',
                          shape: const CircleBorder(),
                          backgroundColor: scheme.surfaceContainerHigh,
                          onPressed: () => memo(null),
                          child: const Icon(Icons.note_add_outlined),
                        ),
                        const SizedBox(width: 14),
                      ],
                      FloatingActionButton(
                        heroTag: 'tx-new',
                        tooltip: _tab == 4 ? 'Add note' : 'Add transaction',
                        shape: const CircleBorder(),
                        backgroundColor: scheme.primary,
                        foregroundColor: scheme.onPrimary,
                        onPressed: () => _tab == 4 ? memo(null) : newTx(null),
                        child: const Icon(Icons.add),
                      ),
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

class TransactionMonthPicker extends StatefulWidget {
  const TransactionMonthPicker({
    super.key,
    required this.current,
    required this.thisMonth,
  });
  final YearMonth current, thisMonth;
  @override
  State<TransactionMonthPicker> createState() => _TransactionMonthPickerState();
}

class _TransactionMonthPickerState extends State<TransactionMonthPicker> {
  late int _year = widget.current.year;
  @override
  Widget build(BuildContext context) => Dialog(
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(4)),
    child: SizedBox(
      width: 300,
      child: Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(
              height: 48,
              child: Row(
                children: [
                  IconButton(
                    tooltip: 'Previous year',
                    onPressed: () => setState(() => _year--),
                    icon: const Icon(Icons.chevron_left),
                  ),
                  Expanded(
                    child: Text(
                      '$_year',
                      textAlign: TextAlign.center,
                      style: const TextStyle(fontSize: 16),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Next year',
                    onPressed: () => setState(() => _year++),
                    icon: const Icon(Icons.chevron_right),
                  ),
                ],
              ),
            ),
            for (var start = 1; start <= 9; start += 4)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8),
                child: Row(
                  children: [
                    for (var month = start; month < start + 4; month++)
                      Expanded(
                        child: Padding(
                          padding: const EdgeInsets.all(3),
                          child: Material(
                            color: YearMonth(_year, month) == widget.current
                                ? Theme.of(context).colorScheme.primaryContainer
                                : Colors.transparent,
                            borderRadius: BorderRadius.circular(3),
                            child: InkWell(
                              onTap: () => Navigator.pop(
                                context,
                                YearMonth(_year, month),
                              ),
                              child: SizedBox(
                                height: 42,
                                child: Center(
                                  child: Text(
                                    transactionMonthLabels[month - 1].toUpperCase(),
                                    style: const TextStyle(fontSize: 14),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  TextButton(
                    onPressed: () => Navigator.pop(context, widget.thisMonth),
                    child: const Text('THIS MONTH'),
                  ),
                  TextButton(
                    onPressed: () => Navigator.pop(context),
                    child: const Text('CLOSE'),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    ),
  );
}
