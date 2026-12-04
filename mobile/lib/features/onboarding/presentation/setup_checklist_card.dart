import 'dart:async';

import 'package:flutter/material.dart';
import 'package:orbit/core/design_system/cards.dart';
import 'package:orbit/core/design_system/display/orbit_list_row.dart';
import 'package:orbit/core/design_system/page_frame.dart';
import 'package:orbit/core/preferences/settings.dart';
import 'package:orbit/shared/ledger/domain/ledger_view.dart';
import 'package:orbit/shared/ledger/domain/models.dart';
import 'package:orbit/shared/ledger/presentation/ledger_scope.dart';

/// One step of Home's "Get started" checklist.
typedef ChecklistItem = ({String id, String label, bool done, String route});

/// The checklist for [s] (PLAN §4): account, first expense, first transfer, features. Pure.
List<ChecklistItem> setupChecklist(LedgerView s) => [
  (id: 'account', label: 'Add an account', done: s.liveAccounts.isNotEmpty, route: 'accountEdit/new'),
  (
    id: 'expense',
    label: 'Add your first expense',
    done: s.txs.any((t) => t.type == TxType.expense),
    route: 'edit/new?type=expense',
  ),
  (
    id: 'transfer',
    label: 'Move money between accounts',
    done: s.txs.any((t) => t.type == TxType.transfer),
    route: 'edit/new?type=transfer',
  ),
  (id: 'features', label: 'Choose your features', done: s.settings.modules.isNotEmpty, route: 'settings/features'),
];

/// The card hides itself at three of four done (D8), when dismissed, and on phones that never saw setup.
bool checklistVisible(String? flag, List<ChecklistItem> items) =>
    flag == SettingsStore.checklistActive && items.where((i) => i.done).length < 3;

/// Home slot 5, id `setup` (R1 allocation 25 Nov).
class SetupChecklistCard extends StatefulWidget {
  const SetupChecklistCard({super.key});

  static const id = 'setup';

  @override
  State<SetupChecklistCard> createState() => _SetupChecklistCardState();
}

class _SetupChecklistCardState extends State<SetupChecklistCard> {
  String? _flag;
  bool _loaded = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_loaded) return;
    _loaded = true;
    unawaited(_load());
  }

  Future<void> _load() async {
    final flag = await LedgerScope.read(context).runtime.settingsStore.checklist();
    if (mounted) setState(() => _flag = flag);
  }

  Future<void> _dismiss() async {
    setState(() => _flag = SettingsStore.checklistDismissed);
    await LedgerScope.read(context).runtime.settingsStore.setChecklist(SettingsStore.checklistDismissed);
  }

  @override
  Widget build(BuildContext context) {
    final items = setupChecklist(LedgerScope.of(context).state);
    if (!checklistVisible(_flag, items)) return const SizedBox.shrink();
    final nav = OrbitShell.of(context).nav;
    final done = items.where((i) => i.done).length;
    return SummaryCard(
      title: 'Get started · $done of ${items.length}',
      trailing: IconButton(tooltip: 'Hide Get started', icon: const Icon(Icons.close), onPressed: _dismiss),
      body: Column(
        children: [
          for (final i in items)
            OrbitListRow(
              key: ValueKey('checklist.${i.id}'),
              leading: Icon(i.done ? Icons.check_circle : Icons.radio_button_unchecked),
              headline: i.label,
              chevron: !i.done,
              semanticLabel: '${i.label}. ${i.done ? 'Done' : 'Not done'}',
              onTap: i.done ? null : () => unawaited(nav.push<void>(i.route)),
            ),
        ],
      ),
    );
  }
}
