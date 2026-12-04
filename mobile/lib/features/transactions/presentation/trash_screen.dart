import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:orbit/core/design_system/components.dart';
import 'package:orbit/core/design_system/page_frame.dart';
import 'package:orbit/core/theme/theme.dart';
import 'package:orbit/core/utils/dates.dart';
import 'package:orbit/features/backup/backup.dart' show Backup;
import 'package:orbit/shared/ledger/domain/ledger_view.dart';
import 'package:orbit/shared/ledger/domain/models.dart';
import 'package:orbit/shared/ledger/domain/money.dart';
import 'package:orbit/shared/ledger/presentation/ledger_scope.dart';

String _title(Tx t, LedgerView s) {
  if (t.note.trim().isNotEmpty) return t.note;
  if (t.type == TxType.transfer) {
    return '${s.accountById[t.accountId]?.name ?? ''} → ${s.accountById[t.toAccountId]?.name ?? ''}';
  }
  final label = s.categoryLabel(t.categoryId);
  return label.trim().isEmpty ? 'Entry' : label;
}

String _date(int epoch) {
  final d = DateTime.fromMillisecondsSinceEpoch(epoch);
  const months = [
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
  return '${d.day} ${months[d.month - 1]} ${d.year}';
}

class TrashScreen extends StatelessWidget {
  const TrashScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final store = LedgerScope.of(context);
    final s = store.state;
    final entries = <(Tx, int)>[];
    for (final row in store.trash) {
      try {
        entries.add((
          Backup.txFrom((jsonDecode(row.json) as Map).cast<String, dynamic>()),
          row.deletedAt,
        ));
      } catch (_) {
        /* Skip malformed historical trash rows. */
      }
    }
    return PageFrame(
      route: 'trash',
      child: Column(
        children: [
          OrbitTopBar(
            title: 'Recycle bin',
            back: true,
            actions: [
              if (entries.isNotEmpty) ...[
                TextButton(
                  onPressed: () => store.restoreFromTrash(entries.map((e) => e.$1.id)),
                  child: const Text('Restore all'),
                ),
                TextButton(
                  onPressed: () => showDialog<void>(
                    context: context,
                    builder: (c) => AlertDialog(
                      title: const Text('Empty the recycle bin?'),
                      content: Text(
                        '${countOf(entries.length, 'entry', 'entries')} will be deleted for good. This can\'t be undone.',
                      ),
                      actions: [
                        TextButton(
                          onPressed: () => Navigator.pop(c),
                          child: const Text('Cancel'),
                        ),
                        TextButton(
                          onPressed: () {
                            store.emptyTrash();
                            Navigator.pop(c);
                          },
                          child: const Text(
                            'Empty',
                            style: TextStyle(color: MoneyColors.expense),
                          ),
                        ),
                      ],
                    ),
                  ),
                  child: const Text(
                    'Empty',
                    style: TextStyle(color: MoneyColors.expense),
                  ),
                ),
              ],
            ],
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
            child: Align(
              alignment: Alignment.centerLeft,
              child: Text(
                'Deleted entries stay here for 30 days.',
                style: TextStyle(fontSize: 12, color: Theme.of(context).colorScheme.onSurfaceVariant),
              ),
            ),
          ),
          if (entries.isEmpty) const EmptyNote('The recycle bin is empty.'),
          Expanded(
            child: ListView(
              key: const PageStorageKey('money.trash'),
              children: [
                for (final (t, deletedAt) in entries) ...[
                  InkWell(
                    onTap: () => showDialog<void>(
                      context: context,
                      builder: (c) => AlertDialog(
                        title: Text(_title(t, s)),
                        content: const Text(
                          'Restore this entry, or delete it for good? Deleting it for good can\'t be undone.',
                        ),
                        actions: [
                          TextButton(
                            onPressed: () {
                              store.deleteForever([t.id]);
                              Navigator.pop(c);
                            },
                            child: const Text(
                              'Delete for good',
                              style: TextStyle(color: MoneyColors.expense),
                            ),
                          ),
                          TextButton(
                            onPressed: () {
                              store.restoreFromTrash([t.id]);
                              Navigator.pop(c);
                            },
                            child: const Text('Restore'),
                          ),
                        ],
                      ),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 20,
                        vertical: 10,
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  _title(t, s),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontSize: 14,
                                    height: 19 / 14,
                                  ),
                                ),
                                Text(
                                  '${_date(t.date)} · ${s.accountById[t.accountId]?.name ?? ''} · ${_remaining(deletedAt)}',
                                  maxLines: 1,
                                  style: TextStyle(
                                    fontSize: 12,
                                    height: 16 / 12,
                                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          Padding(
                            padding: const EdgeInsets.only(left: 10),
                            child: Text(
                              AmountPrivacy.of(context).show(
                                money(
                                  t.amount,
                                  s.accountById[t.accountId]?.currency ?? s.mainCurrency,
                                ),
                              ),
                              style: TextStyle(
                                fontSize: 14,
                                color: typeColor(t.type),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const Divider(height: 0.5, thickness: 0.5),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  String _remaining(int deletedAt) {
    final left = trashDays - (LocalDate.today().epochDay - LocalDate.fromEpochMs(deletedAt).epochDay);
    return left <= 1 ? 'removed soon' : '$left days left';
  }
}
