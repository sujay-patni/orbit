import 'package:flutter/material.dart';
import 'package:orbit/core/design_system/components.dart';
import 'package:orbit/core/design_system/page_frame.dart';
import 'package:orbit/core/theme/theme.dart';
import 'package:orbit/shared/ledger/domain/models.dart';
import 'package:orbit/shared/ledger/presentation/ledger_scope.dart';
import 'package:uuid/uuid.dart';

/// Reserved import tags are filtered by LedgerStore.
class TagScreen extends StatelessWidget {
  const TagScreen({super.key});

  Future<void> _edit(BuildContext context, Tag? tag) async {
    final name = await showNameDialog(
      context,
      title: tag == null ? 'Add Tag' : 'Rename Tag',
      initial: tag?.name ?? '',
    );
    if (!context.mounted || name == null) return;
    final store = LedgerScope.read(context);
    final tags = store.state.tags;
    final order = tags.isEmpty ? 0 : tags.map((t) => t.sortOrder).reduce((a, b) => a > b ? a : b);
    await store.saveTag(
      Tag(
        id: tag?.id ?? const Uuid().v4(),
        name: name,
        sortOrder: tag?.sortOrder ?? order + 1,
      ),
    );
  }

  Future<void> _delete(BuildContext context, Tag tag) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Delete tag?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(c, true),
            child: const Text(
              'Delete',
              style: TextStyle(color: MoneyColors.expense),
            ),
          ),
        ],
      ),
    );
    if (!context.mounted || confirmed != true) return;
    await LedgerScope.read(context).deleteTag(tag.id);
  }

  @override
  Widget build(BuildContext context) {
    final s = LedgerScope.of(context).state;
    return PageFrame(
      route: 'tags',
      child: Column(
        children: [
          OrbitTopBar(
            title: 'Tag Settings',
            back: true,
            actions: [
              IconButton(
                tooltip: 'Add tag',
                onPressed: () => _edit(context, null),
                icon: const Icon(Icons.add, size: 20),
              ),
            ],
          ),
          Expanded(
            child: s.tags.isEmpty
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.only(top: 25),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.sell_outlined,
                            size: 56,
                            color: Theme.of(context).colorScheme.onSurfaceVariant,
                          ),
                          Padding(
                            padding: const EdgeInsets.only(top: 6),
                            child: Text(
                              'No data available.',
                              style: TextStyle(
                                fontSize: 14,
                                height: 19 / 14,
                                color: Theme.of(context).colorScheme.onSurfaceVariant,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  )
                : ListView.builder(
                    padding: const EdgeInsets.only(top: 10),
                    itemCount: s.tags.length,
                    itemBuilder: (context, i) {
                      final tag = s.tags[i];
                      return SizedBox(
                        key: ValueKey(tag.id),
                        height: 46,
                        child: Padding(
                          padding: const EdgeInsets.only(left: 23),
                          child: Row(
                            children: [
                              Expanded(
                                child: InkWell(
                                  onTap: () => _edit(context, tag),
                                  child: Text(
                                    tag.name,
                                    style: const TextStyle(
                                      fontSize: 14,
                                      height: 19 / 14,
                                    ),
                                  ),
                                ),
                              ),
                              Text(
                                '${s.txs.where((t) => t.tags.split(',').contains(tag.id)).length}',
                                style: TextStyle(
                                  fontSize: 12,
                                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                                ),
                              ),
                              IconButton(
                                tooltip: 'Edit ${tag.name}',
                                onPressed: () => _edit(context, tag),
                                icon: const Icon(Icons.edit_outlined, size: 20),
                              ),
                              IconButton(
                                tooltip: 'Delete ${tag.name}',
                                onPressed: () => _delete(context, tag),
                                icon: const Icon(
                                  Icons.delete_outline,
                                  size: 20,
                                ),
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}
