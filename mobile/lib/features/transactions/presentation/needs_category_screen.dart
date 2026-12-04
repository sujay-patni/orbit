import 'package:flutter/material.dart';
import 'package:orbit/core/design_system/blocks.dart';
import 'package:orbit/core/design_system/components.dart';
import 'package:orbit/core/design_system/page_frame.dart';
import 'package:orbit/core/utils/dates.dart';
import 'package:orbit/shared/ledger/domain/models.dart';
import 'package:orbit/shared/ledger/presentation/ledger_scope.dart';

class NeedsCategoryScreen extends StatefulWidget {
  const NeedsCategoryScreen({super.key});

  @override
  State<NeedsCategoryScreen> createState() => _NeedsCategoryScreenState();
}

class _NeedsCategoryScreenState extends State<NeedsCategoryScreen> {
  final _selected = <String>{};

  Future<void> _setCategory(List<Tx> rows) async {
    final store = LedgerScope.read(context);
    final state = store.state;
    final generation = store.runtime.datasetGeneration.value;
    final ids = rows.map((row) => row.id).toSet();
    final categories = state.pickableCategories(rows.first.type).toList();
    final category = await showModalBottomSheet<String>(
      context: context,
      builder: (context) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            const ListTile(title: Text('Set category')),
            if (categories.isEmpty) const ListTile(title: Text('Create a category first.')),
            for (final category in categories)
              ListTile(
                title: Text(state.categoryLabel(category.id)),
                onTap: () => Navigator.pop(context, category.id),
              ),
          ],
        ),
      ),
    );
    if (!mounted || category == null) return;
    final current = store.state.uncategorisedEntries.where((row) => ids.contains(row.id));
    await store.updateTxs(
      [for (final row in current) row.copyWith(categoryId: category)],
      expectedDatasetGeneration: generation,
    );
    if (mounted) setState(_selected.clear);
  }

  @override
  Widget build(BuildContext context) {
    final store = LedgerScope.of(context);
    final state = store.state;
    final nav = OrbitShell.of(context).nav;
    final rows = state.uncategorisedEntries;
    final generation = store.runtime.datasetGeneration.value;
    final selected = rows.where((row) => _selected.contains(row.id)).toList();
    final months = <YearMonth, List<Tx>>{};
    for (final row in rows) {
      final month = YearMonth.from(LocalDate.fromEpochMs(row.date));
      months.putIfAbsent(month, () => []).add(row);
    }
    return PageFrame(
      route: 'entries/needs-category',
      child: Column(
        children: [
          const OrbitTopBar(title: 'Entries needing a category', back: true),
          Expanded(
            child: !state.loaded
                ? const LoadingState()
                : rows.isEmpty
                ? const EmptyState(title: 'Every entry has a category.')
                : ListView(
                    children: [
                      for (final month in months.entries) ...[
                        ListTile(
                          title: Text(
                            MaterialLocalizations.of(context).formatMonthYear(
                              DateTime(month.key.year, month.key.month),
                            ),
                          ),
                        ),
                        for (final row in month.value)
                          Row(
                            children: [
                              Checkbox(
                                semanticLabel: 'Select entry',
                                value: _selected.contains(row.id),
                                onChanged: selected.isNotEmpty && selected.first.type != row.type
                                    ? null
                                    : (value) => setState(() {
                                        if (value ?? false) {
                                          _selected.add(row.id);
                                        } else {
                                          _selected.remove(row.id);
                                        }
                                      }),
                              ),
                              Expanded(
                                child: TxRow(t: row, s: state, onClick: () => nav.openTx<void>(row.id)),
                              ),
                              if (row.canMarkBalanceAdjustment)
                                PopupMenuButton<bool>(
                                  tooltip: 'Mark balance adjustment',
                                  onSelected: (opening) => store.markBalanceAdjustment(
                                    row,
                                    opening: opening,
                                    expectedDatasetGeneration: generation,
                                  ),
                                  itemBuilder: (_) => const [
                                    PopupMenuItem(value: false, child: Text('Mark as balance correction')),
                                    PopupMenuItem(value: true, child: Text('Mark as opening balance')),
                                  ],
                                ),
                            ],
                          ),
                      ],
                    ],
                  ),
          ),
          if (selected.isNotEmpty)
            Padding(
              padding: const EdgeInsets.all(OrbitSpacing.s),
              child: FilledButton(onPressed: () => _setCategory(selected), child: const Text('Set category')),
            ),
        ],
      ),
    );
  }
}
