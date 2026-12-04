import 'package:flutter/material.dart';
import 'package:orbit/core/design_system/components.dart';
import 'package:orbit/core/design_system/page_frame.dart';
import 'package:orbit/core/utils/collections.dart';
import 'package:orbit/features/settings/settings.dart' show SettingLine;
import 'package:orbit/shared/ledger/domain/models.dart';
import 'package:orbit/shared/ledger/presentation/ledger_scope.dart';

/// Toolbar Back exits the current mode. System Back
/// always leaves the page, so PageFrame deliberately has no onBack override.
class AccountsSettingsScreen extends StatefulWidget {
  const AccountsSettingsScreen({super.key});
  @override
  State<AccountsSettingsScreen> createState() => _AccountsSettingsScreenState();
}

class _AccountsSettingsScreenState extends State<AccountsSettingsScreen> {
  String _mode = '';
  void _done() => setState(() => _mode = '');

  Future<void> _delete(Account account) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text('Delete ${account.name}?'),
        content: const Text(
          'The account can be restored from Deleted accounts. Its transactions stay.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(c, true),
            child: Text(
              'Delete',
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          ),
        ],
      ),
    );
    if (!mounted || confirmed != true) return;
    await LedgerScope.read(context).saveAccount(account.copyWith(deleted: true));
  }

  void _move(List<Account> list, int index, int direction) {
    final destination = index + direction;
    if (destination < 0 || destination >= list.length) return;
    final firstOrder = list.map((a) => a.sortOrder).reduce((a, b) => a < b ? a : b);
    final reordered = [...list];
    reordered.insert(destination, reordered.removeAt(index));
    LedgerScope.read(context).saveAccounts([
      for (var i = 0; i < reordered.length; i++) reordered[i].copyWith(sortOrder: firstOrder + i),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final store = LedgerScope.of(context);
    final s = store.state;
    final nav = OrbitShell.of(context).nav;
    void edit(Account account) => nav.push<void>('accountEdit/${Uri.encodeComponent(account.id)}');
    return PageFrame(
      route: 'accountsSetting',
      child: Column(
        children: [
          OrbitTopBar(
            title: _mode.isEmpty ? 'Accounts Setting' : _mode,
            back: true,
            onBack: _mode.isEmpty ? null : _done,
            actions: [
              if (_mode.isEmpty) ...[
                IconButton(
                  tooltip: 'Add account',
                  onPressed: () => nav.push<void>('accountEdit/new'),
                  icon: const Icon(Icons.add, size: 20),
                ),
                PopupMenuButton<String>(
                  tooltip: 'Account options',
                  icon: const Icon(Icons.more_vert, size: 20),
                  onSelected: (value) => setState(() => _mode = value),
                  itemBuilder: (_) => [
                    for (final mode in const [
                      'Show/Hide',
                      'Delete',
                      'Modify Orders',
                    ])
                      PopupMenuItem(value: mode, child: Text(mode)),
                  ],
                ),
              ] else
                TextButton(onPressed: _done, child: const Text('Done')),
            ],
          ),
          Expanded(
            child: ListView(
              padding: EdgeInsets.zero,
              children: [
                for (final group in s.groups)
                  ..._group(
                    context,
                    group,
                    sortedStable(
                      s.liveAccounts.where((a) => a.groupId == group.id),
                      (a, b) => a.sortOrder.compareTo(b.sortOrder),
                    ),
                    onEdit: edit,
                    onHide: (a) => store.saveAccount(a.copyWith(hidden: !a.hidden)),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  List<Widget> _group(
    BuildContext context,
    AccountGroup group,
    List<Account> list, {
    required ValueChanged<Account> onEdit,
    required ValueChanged<Account> onHide,
  }) {
    if (list.isEmpty) return const [];
    return [
      Container(
        key: ValueKey('group:${group.id}'),
        height: 54,
        color: Theme.of(context).colorScheme.surfaceContainerLow,
        padding: const EdgeInsets.only(left: 20, top: 28),
        child: Text(
          group.name,
          style: TextStyle(
            fontSize: 14,
            height: 19 / 14,
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          ),
        ),
      ),
      for (var i = 0; i < list.length; i++)
        if (_mode == 'Modify Orders')
          ManagementRow(
            key: ValueKey(list[i].id),
            title: list[i].name,
            leading: const SizedBox.shrink(),
            onOpen: () {},
            onEdit: () => onEdit(list[i]),
            onMove: (direction) => _move(list, i, direction),
          )
        else if (_mode == 'Show/Hide' || _mode == 'Delete')
          InkWell(
            key: ValueKey(list[i].id),
            onTap: () => _mode == 'Delete' ? _delete(list[i]) : onHide(list[i]),
            child: SizedBox(
              height: 46,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20),
                child: Row(
                  children: [
                    Icon(
                      _mode == 'Delete'
                          ? Icons.delete_outline
                          : list[i].hidden
                          ? Icons.visibility_off_outlined
                          : Icons.visibility_outlined,
                      size: 20,
                    ),
                    Padding(
                      padding: const EdgeInsets.only(left: 15),
                      child: Text(
                        list[i].name,
                        style: const TextStyle(fontSize: 14, height: 19 / 14),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          )
        else
          SettingLine(
            list[i].name,
            key: ValueKey(list[i].id),
            onTap: () => onEdit(list[i]),
          ),
    ];
  }
}
