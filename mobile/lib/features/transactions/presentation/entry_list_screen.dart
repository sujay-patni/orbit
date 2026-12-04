import 'package:flutter/material.dart';
import 'package:orbit/core/design_system/blocks.dart';
import 'package:orbit/core/design_system/components.dart';
import 'package:orbit/core/design_system/page_frame.dart';
import 'package:orbit/core/utils/dates.dart';
import 'package:orbit/shared/ledger/domain/models.dart';
import 'package:orbit/shared/ledger/domain/money.dart';
import 'package:orbit/shared/ledger/presentation/ledger_scope.dart';

/// Immutable selection supplied by the report. Stale IDs are skipped on each ledger refresh.
class EntryListArgs {
  EntryListArgs({
    required this.title,
    required Iterable<String> ids,
    this.subtitle,
  }) : ids = Set.unmodifiable(ids);
  final String title;
  final Set<String> ids;

  /// Caller supplies privacy-safe title/subtitle (no unmasked financial values).
  final String? subtitle;
}

/// Read-only entries behind a report number. No selection or bulk actions.
class EntryListScreen extends StatelessWidget {
  const EntryListScreen({super.key, this.args});
  final EntryListArgs? args;

  @override
  Widget build(BuildContext context) {
    final s = LedgerScope.of(context).state;
    final nav = OrbitShell.of(context).nav;
    final entries = s.txs.where((t) => args?.ids.contains(t.id) ?? false).toList()
      ..sort((a, b) {
        final date = b.date.compareTo(a.date);
        return date == 0 ? a.id.compareTo(b.id) : date;
      });
    String currency(Tx t) => s.accountById[t.accountId]?.currency ?? s.mainCurrency;
    final days = <LocalDate, Map<String, List<Tx>>>{};
    final totals = <String, int>{};
    for (final t in entries) {
      final code = currency(t);
      days.putIfAbsent(LocalDate.fromEpochMs(t.date), () => {}).putIfAbsent(code, () => []).add(t);
      totals.update(code, (v) => v + t.amount, ifAbsent: () => t.amount);
    }
    int sum(List<Tx> list, String type) => list.where((t) => t.type == type).fold(0, (v, t) => v + t.amount);
    final codes = totals.keys.toList()..sort();
    return PageFrame(
      route: 'entries',
      child: Column(
        children: [
          OrbitTopBar(title: args?.title ?? 'Entries', back: true),
          Expanded(
            child: !s.loaded
                ? const LoadingState()
                : entries.isEmpty
                ? const EmptyState(
                    title: 'No entries',
                    message: 'These entries are no longer available.',
                  )
                : ListView(
                    key: const PageStorageKey('common.entries'),
                    children: [
                      if (args?.subtitle != null)
                        Padding(
                          padding: const EdgeInsets.all(OrbitSpacing.s),
                          child: Text(
                            args!.subtitle!,
                            style: OrbitText.dim(context, OrbitText.rowSecondary),
                          ),
                        ),
                      Padding(
                        padding: const EdgeInsets.all(OrbitSpacing.s),
                        child: Text(
                          '${entries.length} ${entries.length == 1 ? 'entry' : 'entries'}',
                          style: OrbitText.dim(context, OrbitText.rowSecondary),
                        ),
                      ),
                      for (final code in codes)
                        LabelAmountRow(
                          label: 'Total ($code)',
                          amount: money(totals[code]!, code),
                        ),
                      for (final day in days.entries)
                        for (final group in day.value.entries) ...[
                          DayHeader(
                            day: day.key,
                            income: sum(group.value, TxType.income),
                            expense: sum(group.value, TxType.expense),
                            currency: group.key,
                          ),
                          for (final t in group.value) TxRow(t: t, s: s, onClick: () => nav.openTx<void>(t.id)),
                        ],
                    ],
                  ),
          ),
        ],
      ),
    );
  }
}
