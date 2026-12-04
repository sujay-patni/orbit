import 'dart:async';

import 'package:flutter/material.dart';
import 'package:orbit/core/design_system/components.dart';
import 'package:orbit/core/design_system/page_frame.dart';
import 'package:orbit/core/design_system/pickers/orbit_picker_sheet.dart';
import 'package:orbit/core/theme/theme.dart';
import 'package:orbit/core/utils/dates.dart';
import 'package:orbit/features/transactions/presentation/memo_screen.dart';
import 'package:orbit/shared/ledger/domain/ledger_view.dart';
import 'package:orbit/shared/ledger/domain/models.dart';
import 'package:orbit/shared/ledger/domain/money.dart';
import 'package:orbit/shared/ledger/domain/periods.dart';

List<LocalDate> transactionCalendarDays(Period period, LedgerView s) {
  final start = weekPeriod(period.start, s.settings).start;
  final end = maxDate(
    weekPeriod(period.endInclusive, s.settings).endExclusive,
    start.plusDays(42),
  );
  return [for (var d = start; d.isBefore(end); d = d.plusDays(1)) d];
}

class CalendarTransactionView extends StatefulWidget {
  const CalendarTransactionView({
    super.key,
    required this.s,
    required this.period,
    required this.txs,
    required this.onOpen,
    required this.onNew,
    required this.onMemo,
    this.carry = 0,
  });
  final LedgerView s;
  final Period period;
  final List<Tx> txs;
  final int carry;
  final ValueChanged<String> onOpen;
  final ValueChanged<String?> onNew, onMemo;
  @override
  State<CalendarTransactionView> createState() => _CalendarTransactionViewState();
}

class _CalendarTransactionViewState extends State<CalendarTransactionView> {
  LocalDate? _selected;
  late final _view = ValueNotifier(widget);

  @override
  void didUpdateWidget(CalendarTransactionView oldWidget) {
    super.didUpdateWidget(oldWidget);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _view.value = widget;
    });
  }

  @override
  void dispose() {
    _view.dispose();
    super.dispose();
  }

  Future<void> _open(LocalDate day) async {
    setState(() => _selected = day);
    await showOrbitPickerSheet<void>(
      context,
      builder: (context, _, _) => ValueListenableBuilder<CalendarTransactionView>(
        valueListenable: _view,
        builder: (context, input, _) => CalendarDaySheet(
          s: input.s,
          initialDay: day,
          txs: input.txs,
          carry: input.carry,
          carryDay: input.period.start,
          onDay: (day) {
            if (mounted) setState(() => _selected = day);
          },
          onOpen: input.onOpen,
          onNew: input.onNew,
          onMemo: input.onMemo,
        ),
      ),
    );
    if (mounted) setState(() => _selected = null);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final tokens = OrbitTokens.of(context);
    final days = transactionCalendarDays(widget.period, widget.s);
    final byDay = <LocalDate, List<Tx>>{};
    for (final t in widget.txs) {
      byDay.putIfAbsent(LocalDate.fromEpochMs(t.date), () => []).add(t);
    }
    const dow = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
    final today = LocalDate.today();
    return LayoutBuilder(
      builder: (context, constraints) {
        final height = (constraints.maxHeight - 17) / (days.length ~/ 7);
        return SingleChildScrollView(
          child: Column(
            children: [
              SizedBox(
                height: 17,
                child: Row(
                  children: [
                    for (final day in days.take(7))
                      Expanded(
                        child: FitText(
                          dow[day.dayOfWeek - 1],
                          fontSize: 11,
                          minFontSize: 8,
                          textAlign: TextAlign.center,
                          color: day.dayOfWeek == sunday
                              ? tokens.expense
                              : (day.dayOfWeek == saturday ? tokens.income : scheme.onSurfaceVariant),
                        ),
                      ),
                  ],
                ),
              ),
              for (var index = 0; index < days.length; index += 7)
                Row(
                  children: [
                    for (final day in days.skip(index).take(7))
                      Expanded(
                        child: _cell(day, byDay[day] ?? [], today, height),
                      ),
                  ],
                ),
            ],
          ),
        );
      },
    );
  }

  Widget _cell(LocalDate day, List<Tx> txs, LocalDate today, double height) {
    final scheme = Theme.of(context).colorScheme;
    final tokens = OrbitTokens.of(context);
    final inMonth = widget.period.contains(day);
    final (i0, e0) = widget.s.sums(txs);
    final carry = day == widget.period.start ? widget.carry : 0;
    final income = i0 + (carry > 0 ? carry : 0), expense = e0 + (carry < 0 ? -carry : 0);
    final transfersOnly = income == 0 && expense == 0 && txs.any((t) => t.type == TxType.transfer);
    final showNet = (income != 0 && expense != 0) || transfersOnly;
    final dateColor = day == today
        ? scheme.onInverseSurface
        : switch (day.dayOfWeek) {
            sunday => tokens.expense,
            saturday => tokens.income,
            _ => inMonth ? scheme.onSurface : scheme.onSurfaceVariant,
          };
    final currency = widget.s.mainCurrency;
    final privacy = AmountPrivacy.of(context);
    String number(int value) => money(value, currency).replaceAll(symbol(currency), '');
    String label(int value) => privacy.show(number(value));
    final amounts = [
      if (income != 0) 'Income $currency ${number(income).trim()}',
      if (expense != 0) 'Expenses $currency ${number(expense).trim()}',
      if (showNet) 'Total $currency ${number(income - expense).trim()}',
    ];
    void openDay() => unawaited(_open(day));
    Widget value(String text, Color color) => SizedBox(
      height: 24,
      width: double.infinity,
      child: Center(
        child: SizedBox(
          width: double.infinity,
          child: FitText(
            text,
            color: color,
            fontSize: 8,
            minFontSize: 6,
            textAlign: TextAlign.end,
          ),
        ),
      ),
    );
    return Semantics(
      button: true,
      label: MaterialLocalizations.of(context).formatFullDate(day.toDateTime()),
      value: amounts.isEmpty
          ? null
          : privacy.hidden
          ? 'Amounts hidden'
          : amounts.join(', '),
      excludeSemantics: true,
      onTap: openDay,
      child: InkWell(
        key: ValueKey('day:$day'),
        onTap: openDay,
        child: Container(
          height: height,
          decoration: BoxDecoration(
            border: Border.all(width: 0.5, color: scheme.outlineVariant),
            color: day == _selected ? scheme.primaryContainer : (inMonth ? scheme.surface : scheme.surfaceContainerLow),
          ),
          child: ClipRect(
            child: OverflowBox(
              alignment: Alignment.topLeft,
              minHeight: 0,
              maxHeight: double.infinity,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: double.infinity,
                    color: day == today ? scheme.inverseSurface : Colors.transparent,
                    padding: const EdgeInsets.only(left: 2),
                    child: Text(
                      day.day == 1 ? '1.${day.month}' : '${day.day}',
                      style: TextStyle(
                        fontSize: 10,
                        height: 13 / 10,
                        color: dateColor,
                      ),
                    ),
                  ),
                  const SizedBox(height: 6),
                  value(
                    income != 0 ? label(income) : '',
                    tokens.income,
                  ),
                  value(
                    expense != 0 ? label(expense) : '',
                    tokens.expense,
                  ),
                  value(
                    showNet ? label(income - expense) : '',
                    scheme.onSurfaceVariant,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class CalendarDaySheet extends StatefulWidget {
  const CalendarDaySheet({
    super.key,
    required this.s,
    required this.initialDay,
    required this.txs,
    required this.carry,
    required this.carryDay,
    required this.onOpen,
    required this.onNew,
    required this.onMemo,
    this.onDay,
  });
  final LedgerView s;
  final LocalDate initialDay, carryDay;
  final List<Tx> txs;
  final int carry;
  final ValueChanged<String> onOpen;
  final ValueChanged<String?> onNew, onMemo;
  final ValueChanged<LocalDate>? onDay;
  @override
  State<CalendarDaySheet> createState() => _CalendarDaySheetState();
}

class _CalendarDaySheetState extends State<CalendarDaySheet> {
  late LocalDate _day = widget.initialDay;
  @override
  void didUpdateWidget(CalendarDaySheet oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.carryDay != widget.carryDay) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && ModalRoute.of(context)?.isCurrent == true) {
          Navigator.pop(context);
        }
      });
    }
  }

  void _shift(int amount) {
    setState(() => _day = _day.plusDays(amount));
    widget.onDay?.call(_day);
  }

  void _navigate(VoidCallback next) {
    Navigator.pop(context);
    next();
  }

  void _memo() => _navigate(() => widget.onMemo('day:${_day.epochDay}'));
  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final tokens = OrbitTokens.of(context);
    final rows = widget.txs.where((t) => LocalDate.fromEpochMs(t.date) == _day).toList();
    final carry = _day == widget.carryDay ? widget.carry : 0;
    final (income, expense) = widget.s.sums(rows);
    return Column(
      children: [
        const SizedBox(height: 10),
        DayHeader(
          day: _day,
          income: income + (carry > 0 ? carry : 0),
          expense: expense + (carry < 0 ? -carry : 0),
          currency: widget.s.mainCurrency,
          onMemo: _memo,
        ),
        Expanded(
          child: Stack(
            children: [
              ListView(
                children: [
                  if (rows.isEmpty && carry == 0) const EmptyNote('No data available.'),
                  for (final t in rows)
                    TxRow(
                      key: ValueKey(t.id),
                      t: t,
                      s: widget.s,
                      onClick: () => _navigate(() => widget.onOpen(t.id)),
                    ),
                  for (final memo in widget.s.memos.where(
                    (m) => LocalDate.fromEpochMs(m.date) == _day,
                  ))
                    MemoRow(
                      key: ValueKey('memo${memo.id}'),
                      memo: memo,
                      onOpen: () => _navigate(() => widget.onMemo(memo.id)),
                    ),
                  if (carry != 0)
                    SizedBox(
                      height: 50,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 15),
                        child: Row(
                          children: [
                            const Expanded(
                              child: Text(
                                'Carry-over',
                                style: TextStyle(fontSize: 12),
                              ),
                            ),
                            Text(
                              AmountPrivacy.of(context).show(money(carry, widget.s.mainCurrency)),
                              style: TextStyle(
                                fontSize: 14,
                                color: carry > 0 ? tokens.income : tokens.expense,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  const SizedBox(height: 80),
                ],
              ),
              Positioned(
                right: 14,
                bottom: 18,
                child: Row(
                  children: [
                    FloatingActionButton(
                      heroTag: 'calendar-note',
                      tooltip: 'Add note',
                      shape: const CircleBorder(),
                      backgroundColor: scheme.surfaceContainerHigh,
                      onPressed: _memo,
                      child: const Icon(Icons.add),
                    ),
                    const SizedBox(width: 14),
                    FloatingActionButton(
                      heroTag: 'calendar-tx',
                      tooltip: 'Add transaction',
                      shape: const CircleBorder(),
                      backgroundColor: scheme.primary,
                      foregroundColor: scheme.onPrimary,
                      onPressed: () => _navigate(() => widget.onNew('day:${_day.epochDay}')),
                      child: const Icon(Icons.add),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        Container(
          height: 60,
          color: scheme.surfaceContainerLow,
          child: Row(
            children: [
              SizedBox(
                width: 80,
                height: double.infinity,
                child: InkWell(
                  onTap: () => _shift(-1),
                  child: const Icon(
                    Icons.chevron_left,
                    semanticLabel: 'Previous day',
                    size: 18,
                  ),
                ),
              ),
              SizedBox(
                width: 80,
                height: double.infinity,
                child: InkWell(
                  onTap: () => _shift(1),
                  child: const Icon(
                    Icons.chevron_right,
                    semanticLabel: 'Next day',
                    size: 18,
                  ),
                ),
              ),
              Expanded(
                child: InkWell(
                  onTap: () => Navigator.pop(context),
                  child: const SizedBox(
                    height: double.infinity,
                    child: Center(
                      child: Text(
                        'Close',
                        style: TextStyle(fontSize: 14, height: 19 / 14),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
