import 'package:flutter/material.dart';
import 'package:orbit/core/design_system/components.dart';
import 'package:orbit/core/design_system/page_frame.dart';
import 'package:orbit/shared/ledger/domain/models.dart';
import 'package:orbit/shared/ledger/presentation/ledger_scope.dart';
import 'package:uuid/uuid.dart';

class GroupSettingsScreen extends StatelessWidget {
  const GroupSettingsScreen({super.key});

  Future<void> _edit(BuildContext context, AccountGroup? group) async {
    final value = await showDialog<(String, String)>(
      context: context,
      builder: (_) => _GroupForm(group: group),
    );
    if (!context.mounted || value == null) return;
    final store = LedgerScope.read(context);
    final groups = store.state.groups;
    final order = groups.isEmpty ? 0 : groups.map((g) => g.sortOrder).reduce((a, b) => a > b ? a : b);
    await store.saveGroup(
      group?.copyWith(name: value.$1, kind: value.$2) ??
          AccountGroup(
            id: const Uuid().v4(),
            name: value.$1,
            kind: value.$2,
            sortOrder: order + 1,
          ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final store = LedgerScope.of(context);
    final groups = store.state.groups;
    return PageFrame(
      route: 'groups',
      child: Column(
        children: [
          OrbitTopBar(
            title: 'Account Group',
            back: true,
            actions: [
              IconButton(
                tooltip: 'Add group',
                onPressed: () => _edit(context, null),
                icon: const Icon(Icons.add, size: 20),
              ),
            ],
          ),
          Expanded(
            child: ListView.builder(
              padding: const EdgeInsets.only(top: 10),
              itemCount: groups.length,
              itemBuilder: (context, i) {
                final group = groups[i];
                return ManagementRow(
                  key: ValueKey(group.id),
                  title: group.name,
                  subtitle: group.kind == GroupKind.card
                      ? 'Card'
                      : group.kind == GroupKind.debit
                      ? 'Debit Card'
                      : null,
                  leading: Icon(
                    Icons.account_balance_wallet_outlined,
                    size: 22,
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                  onOpen: () => _edit(context, group),
                  onEdit: () => _edit(context, group),
                  onMove: (direction) async {
                    final j = i + direction;
                    if (j < 0 || j >= groups.length) return;
                    final other = groups[j];
                    await store.saveGroup(
                      group.copyWith(sortOrder: other.sortOrder),
                    );
                    await store.saveGroup(
                      other.copyWith(sortOrder: group.sortOrder),
                    );
                  },
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _GroupForm extends StatefulWidget {
  const _GroupForm({this.group});
  final AccountGroup? group;
  @override
  State<_GroupForm> createState() => _GroupFormState();
}

class _GroupFormState extends State<_GroupForm> {
  late final name = TextEditingController(text: widget.group?.name ?? '');
  late String kind = widget.group?.kind ?? GroupKind.bank;
  @override
  void dispose() {
    name.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // 0.6 F4 §18.12/§18.15: the five types, plus this group's own older kind when it has one.
    final choices = GroupKind.choicesFor(widget.group?.kind);
    return AlertDialog(
      title: Text(widget.group == null ? 'Add Account Group' : 'Account Group'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextField(
            controller: name,
            maxLines: 1,
            decoration: const InputDecoration(
              labelText: 'Name',
              border: OutlineInputBorder(),
            ),
          ),
          Picker<String>(
            label: 'Type',
            shown: choices.where((c) => c.$1 == kind).firstOrNull?.$2 ?? kind,
            options: choices,
            onPick: (value) => setState(() => kind = value),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        TextButton(
          onPressed: () {
            if (name.text.trim().isNotEmpty) {
              Navigator.pop(context, (name.text.trim(), kind));
            }
          },
          child: const Text('Save'),
        ),
      ],
    );
  }
}
