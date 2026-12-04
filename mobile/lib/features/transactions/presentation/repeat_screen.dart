import 'package:flutter/material.dart';
import 'package:orbit/core/design_system/page_frame.dart';
import 'package:orbit/core/preferences/settings.dart';
import 'package:orbit/core/theme/theme.dart';
import 'package:orbit/core/utils/dates.dart';
import 'package:orbit/features/settings/settings.dart' show MoreChoice;
import 'package:orbit/shared/ledger/domain/ledger_view.dart';
import 'package:orbit/shared/ledger/domain/models.dart';
import 'package:orbit/shared/ledger/domain/money.dart';
import 'package:orbit/shared/ledger/presentation/ledger_scope.dart';

/// Selection is entered/exited by the delete action;
/// Back leaves the page even while selecting, matching the reference.
class RepeatScreen extends StatefulWidget {
  const RepeatScreen({super.key});
  @override
  State<RepeatScreen> createState() => _RepeatScreenState();
}

class _RepeatScreenState extends State<RepeatScreen> {
  bool _selecting = false;
  final _selected = <String>{};

  Future<void> _delete() async {
    if (!_selecting) {
      setState(() => _selecting = true);
      return;
    }
    if (_selected.isEmpty) {
      setState(() => _selecting = false);
      return;
    }
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Delete selected recurring entries?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(c, true),
            child: Text(
              'Delete',
              style: TextStyle(color: Theme.of(c).colorScheme.error),
            ),
          ),
        ],
      ),
    );
    if (!mounted || confirmed != true) return;
    final ids = _selected.toList();
    final store = LedgerScope.read(context);
    setState(() {
      _selected.clear();
      _selecting = false;
    });
    for (final id in ids) {
      await store.deleteRecurring(id);
    }
  }

  void _timing() {
    final store = LedgerScope.read(context);
    showDialog<void>(
      context: context,
      builder: (c) => MoreChoice<String>(
        title: 'Timing of reflection',
        options: const [
          (Settings.repeatOnDate, 'On the date'),
          (Settings.repeatFirstOfMonth, 'On the first day of every month'),
        ],
        current: store.state.settings.repeatTiming,
        onPick: (value) {
          store.updateSettings(
            store.state.settings.copyWith(repeatTiming: value),
          );
          Navigator.pop(c);
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = LedgerScope.of(context).state;
    final privacy = AmountPrivacy.of(context);
    final nav = OrbitShell.of(context).nav;
    return PageFrame(
      route: 'repeats',
      child: Column(
        children: [
          OrbitTopBar(
            title: 'Repeat Setting',
            back: true,
            actions: [
              IconButton(
                tooltip: 'Delete recurring entries',
                onPressed: _delete,
                icon: const Icon(Icons.delete_outline, size: 20),
              ),
              IconButton(
                tooltip: 'Add recurring entry',
                onPressed: () => nav.newTx<void>(preset: 'repeat'),
                icon: const Icon(Icons.add, size: 20),
              ),
            ],
          ),
          Expanded(
            child: ListView(
              padding: EdgeInsets.zero,
              children: [
                InkWell(
                  onTap: _timing,
                  child: SizedBox(
                    height: 50,
                    child: Padding(
                      padding: const EdgeInsets.only(left: 20, right: 15),
                      child: Row(
                        children: [
                          const Expanded(
                            child: Text(
                              'Timing of reflection',
                              style: TextStyle(fontSize: 14, height: 20 / 14),
                            ),
                          ),
                          Text(
                            s.settings.repeatTiming == Settings.repeatOnDate
                                ? 'On the date'
                                : 'On the first day of every month',
                            style: TextStyle(
                              fontSize: 14,
                              height: 20 / 14,
                              color: Theme.of(context).colorScheme.onSurfaceVariant,
                            ),
                          ),
                          const Icon(Icons.keyboard_arrow_right, size: 20),
                        ],
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                for (final group in const [
                  (TxType.income, 'Income'),
                  (TxType.expense, 'Expenses'),
                  (TxType.transfer, 'Transfer'),
                ])
                  if (s.recurring.any((r) => r.type == group.$1)) ...[
                    Container(
                      key: ValueKey('repeat-group:${group.$1}'),
                      height: 47,
                      color: Theme.of(context).colorScheme.surfaceContainerLow,
                      padding: const EdgeInsets.only(
                        left: 23,
                        right: 15,
                        top: 19,
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              group.$2,
                              style: const TextStyle(
                                fontSize: 14,
                                height: 19 / 14,
                              ),
                            ),
                          ),
                          Text(
                            privacy.show(
                              money(
                                s.recurring
                                    .where(
                                      (r) => r.type == group.$1 && r.active,
                                    )
                                    .fold<int>(
                                      0,
                                      (total, r) =>
                                          total +
                                          s.toMain(
                                            s.recurringAmount(r),
                                            r.accountId,
                                          ),
                                    ),
                                s.mainCurrency,
                              ),
                            ),
                            style: TextStyle(
                              fontSize: 14,
                              height: 19 / 14,
                              color: _typeColor(context, group.$1),
                            ),
                          ),
                        ],
                      ),
                    ),
                    for (final r in s.recurring.where(
                      (r) => r.type == group.$1,
                    ))
                      _RepeatRow(
                        r: r,
                        s: s,
                        selected: _selected.contains(r.id),
                        onTap: () {
                          if (_selecting) {
                            setState(() {
                              if (!_selected.remove(r.id)) _selected.add(r.id);
                            });
                          } else {
                            nav.newTx<void>(preset: 'rec:${r.id}');
                          }
                        },
                      ),
                  ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _RepeatRow extends StatelessWidget {
  const _RepeatRow({
    required this.r,
    required this.s,
    required this.selected,
    required this.onTap,
  });
  final Recurring r;
  final LedgerView s;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final account = s.accountById[r.accountId]?.name ?? '';
    final references = r.type == TxType.transfer
        ? '$account → ${s.accountById[r.toAccountId]?.name ?? ''}'
        : '$account  ${s.categoryLabel(r.categoryId)}';
    final date = LocalDate.fromEpochMs(r.nextDate);
    final scheme = Theme.of(context).colorScheme;
    final dateLabel =
        '${date.day.toString().padLeft(2, '0')}/${date.month.toString().padLeft(2, '0')}/${date.year.toString().padLeft(4, '0')}';
    return InkWell(
      key: ValueKey(r.id),
      onTap: onTap,
      child: Container(
        height: 55,
        color: selected ? scheme.primaryContainer : Colors.transparent,
        padding: const EdgeInsets.symmetric(horizontal: 15),
        child: Row(
          children: [
            SizedBox(
              width: 95,
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    dateLabel,
                    maxLines: 1,
                    softWrap: false,
                    style: const TextStyle(fontSize: 12, height: 16 / 12),
                  ),
                  const SizedBox(height: 1),
                  Text(
                    Frequency.label(r.frequency),
                    maxLines: 1,
                    softWrap: false,
                    style: TextStyle(
                      fontSize: 10,
                      height: 13 / 10,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
            Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    r.note.trim().isEmpty ? references : r.note,
                    maxLines: 1,
                    style: TextStyle(
                      fontSize: 14,
                      height: 19 / 14,
                      color: r.active ? scheme.onSurface : scheme.outline,
                    ),
                  ),
                  if (r.note.trim().isNotEmpty)
                    Text(
                      references,
                      maxLines: 1,
                      style: TextStyle(
                        fontSize: 12,
                        height: 16 / 12,
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                ],
              ),
            ),
            SizedBox(
              width: 95,
              child: Text(
                AmountPrivacy.of(context).show(
                  money(
                    r.amount,
                    r.currency ?? s.accountById[r.accountId]?.currency ?? s.mainCurrency,
                  ),
                ),
                textAlign: TextAlign.end,
                style: TextStyle(
                  fontSize: 14,
                  height: 19 / 14,
                  color: _typeColor(context, r.type),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Entry-type colours for the active theme. In dark these equal the shared `typeColor` values.
Color _typeColor(BuildContext context, String type) {
  final tokens = OrbitTokens.of(context);
  return switch (type) {
    TxType.income => tokens.income,
    TxType.expense => tokens.expense,
    _ => tokens.transfer,
  };
}
