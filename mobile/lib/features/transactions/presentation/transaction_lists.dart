import 'package:flutter/material.dart';
import 'package:orbit/core/design_system/components.dart';
import 'package:orbit/core/design_system/page_frame.dart';
import 'package:orbit/core/theme/theme.dart';
import 'package:orbit/core/utils/dates.dart';
import 'package:orbit/features/transactions/presentation/memo_screen.dart';
import 'package:orbit/shared/ledger/domain/ledger_view.dart';
import 'package:orbit/shared/ledger/domain/models.dart';
import 'package:orbit/shared/ledger/domain/money.dart';

/// The parent evaluates period rows for both Transactions and Search.
class DailyTransactionList extends StatelessWidget {
  const DailyTransactionList({
    super.key,
    required this.s,
    required this.txs,
    required this.onOpen,
    required this.onToggle,
    this.upcoming = const [],
    this.selected = const {},
    this.carry = 0,
    this.carryDay,
    this.memos = const [],
    this.onMemo,
    this.onNewOnDay,
    this.onRepeats,
  });
  final LedgerView s;
  final List<Tx> txs;
  final List<Upcoming> upcoming;
  final Set<String> selected;
  final int carry;
  final LocalDate? carryDay;
  final List<Memo> memos;
  final ValueChanged<String> onOpen, onToggle;
  final ValueChanged<String?>? onMemo;
  final ValueChanged<LocalDate>? onNewOnDay;
  final VoidCallback? onRepeats;

  @override
  Widget build(BuildContext context) {
    final byDay = <LocalDate, List<Tx>>{};
    for (final t in txs) {
      byDay.putIfAbsent(LocalDate.fromEpochMs(t.date), () => []).add(t);
    }
    for (final m in memos) {
      byDay.putIfAbsent(LocalDate.fromEpochMs(m.date), () => []);
    }
    if (carry != 0 && carryDay != null) byDay.putIfAbsent(carryDay!, () => []);
    final days = byDay.keys.toList()..sort((a, b) => b.compareTo(a));
    final repeats = repeatSummary([
      for (final u in upcoming)
        RepeatItem(
          u.r.note.trim().isEmpty ? s.categoryLabel(u.r.categoryId) : u.r.note,
          LocalDate.fromEpochMs(u.date),
          u.r.type,
          u.r.amount,
          u.r.currency ?? s.accountById[u.r.accountId]?.currency ?? s.mainCurrency,
        ),
    ]);
    final children = <Widget>[
      if (repeats != null) ...[
        RepeatSummaryRow(
          key: const ValueKey('repeats'),
          summary: repeats,
          onClick: onRepeats ?? () {},
        ),
        const SizedBox(height: 6),
      ],
      if (days.isEmpty && upcoming.isEmpty) const EmptyNote('No data available.'),
    ];
    for (final day in days) {
      final list = byDay[day]!;
      final dayCarry = day == carryDay ? carry : 0;
      final (income, expense) = s.sums(list);
      children.add(
        DayHeader(
          key: ValueKey('h$day'),
          day: day,
          income: income + (dayCarry > 0 ? dayCarry : 0),
          expense: expense + (dayCarry < 0 ? -dayCarry : 0),
          currency: s.mainCurrency,
          onClick: onNewOnDay == null ? null : () => onNewOnDay!(day),
        ),
      );
      for (final (index, t) in list.indexed) {
        if (index > 0) {
          children.add(
            Padding(
              padding: const EdgeInsets.only(left: 15),
              child: Divider(height: 0.5, thickness: 0.5, color: Theme.of(context).colorScheme.outlineVariant),
            ),
          );
        }
        children.add(
          TxRow(
            key: ValueKey(t.id),
            t: t,
            s: s,
            selected: selected.contains(t.id),
            onClick: () => selected.isEmpty ? onOpen(t.id) : onToggle(t.id),
            onLongClick: () => onToggle(t.id),
          ),
        );
      }
      for (final m in memos.where(
        (m) => LocalDate.fromEpochMs(m.date) == day,
      )) {
        children.add(
          MemoRow(
            key: ValueKey('memo${m.id}'),
            memo: m,
            onOpen: () => onMemo?.call(m.id),
          ),
        );
      }
      if (dayCarry != 0) {
        children.add(
          CarryOverRow(
            key: ValueKey('carry$day'),
            amount: dayCarry,
            currency: s.mainCurrency,
          ),
        );
      }
      children.add(SizedBox(key: ValueKey('gap$day'), height: 6));
    }
    children.add(const SizedBox(height: 120));
    return ListView(
      key: const PageStorageKey('money.txs.daily'),
      children: children,
    );
  }
}

class CarryOverRow extends StatelessWidget {
  const CarryOverRow({super.key, required this.amount, required this.currency});
  final int amount;
  final String currency;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
    child: Row(
      children: [
        Expanded(
          child: Text(
            'Carry-over',
            style: Theme.of(context).textTheme.labelMedium
                ?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
          ),
        ),
        Text(
          AmountPrivacy.of(context).show(money(amount.abs(), currency)),
          style: Theme.of(context).textTheme.bodyMedium?.copyWith(
            color: amount >= 0 ? OrbitTokens.of(context).income : OrbitTokens.of(context).expense,
          ),
        ),
      ],
    ),
  );
}

/// Exact evaluated hits feed both summary and rows; does not introduce carry-over, notes or repeats.
class SearchResults extends StatelessWidget {
  const SearchResults({
    super.key,
    required this.s,
    required this.hits,
    required this.onOpen,
  });
  final LedgerView s;
  final List<Tx> hits;
  final ValueChanged<String> onOpen;
  @override
  Widget build(BuildContext context) {
    final (income, expense) = s.sums(hits);
    return Column(
      children: [
        SummaryStrip(
          income: income,
          expense: expense,
          currency: s.mainCurrency,
        ),
        Expanded(
          child: DailyTransactionList(
            s: s,
            txs: hits,
            onOpen: onOpen,
            onToggle: (_) {},
          ),
        ),
      ],
    );
  }
}
