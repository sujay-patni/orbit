import 'package:flutter/material.dart';
import 'package:orbit/core/design_system/components.dart';
import 'package:orbit/core/design_system/page_frame.dart';
import 'package:orbit/core/theme/theme.dart';
import 'package:orbit/core/utils/collections.dart';
import 'package:orbit/shared/ledger/domain/models.dart';
import 'package:orbit/shared/ledger/presentation/ledger_scope.dart';
import 'package:uuid/uuid.dart';

/// category hierarchy, archive/restore and ordering.
class CategorySettingsScreen extends StatefulWidget {
  const CategorySettingsScreen({super.key, required this.type});
  final String type;

  @override
  State<CategorySettingsScreen> createState() => _CategorySettingsScreenState();
}

class _CategorySettingsScreenState extends State<CategorySettingsScreen> {
  String? _parentId;
  bool _showArchived = false;
  final _selected = <String>{};

  void _back() => setState(() {
    if (_selected.isNotEmpty) {
      _selected.clear();
    } else {
      _parentId = null;
    }
  });

  Future<void> _edit(Category? category, String? parent) async {
    final name = await showNameDialog(
      context,
      title: category != null
          ? 'Rename'
          : parent != null
          ? 'Add Subcategory'
          : 'Add Category',
      initial: category?.name ?? '',
    );
    if (!mounted || name == null) return;
    final store = LedgerScope.read(context);
    final categories = store.state.categories;
    final order = categories.isEmpty ? 0 : categories.map((c) => c.sortOrder).reduce((a, b) => a > b ? a : b);
    await store.saveCategory(
      category?.copyWith(name: name) ??
          Category(
            id: const Uuid().v4(),
            name: name,
            type: widget.type,
            parentId: parent,
            sortOrder: order + 1,
            archived: false,
          ),
    );
  }

  Future<void> _delete(List<Category> list) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Delete selected categories?'),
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
    if (!mounted || confirmed != true) return;
    final store = LedgerScope.read(context);
    final deleting = list.where((c) => _selected.contains(c.id)).toList();
    setState(_selected.clear);
    for (final category in deleting) {
      await store.deleteCategory(category);
    }
  }

  void _move(List<Category> list, int index, int direction) {
    final destination = index + direction;
    if (destination < 0 || destination >= list.length) return;
    final firstOrder = list.map((c) => c.sortOrder).reduce((a, b) => a < b ? a : b);
    final reordered = [...list];
    reordered.insert(destination, reordered.removeAt(index));
    LedgerScope.read(context).saveCategories([
      for (var i = 0; i < reordered.length; i++) reordered[i].copyWith(sortOrder: firstOrder + i),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final store = LedgerScope.of(context);
    final s = store.state;
    final list = sortedStable(
      s.categories.where(
        (c) => !c.isSystem && c.type == widget.type && c.parentId == _parentId && (_showArchived || !c.archived),
      ),
      (a, b) => a.sortOrder.compareTo(b.sortOrder),
    );
    final title =
        s.categoryById[_parentId]?.name ?? (widget.type == TxType.income ? 'Income Category' : 'Expenses Category');
    return PageFrame(
      route: 'categories/${widget.type}',
      onBack: _selected.isNotEmpty || _parentId != null ? _back : null,
      child: Column(
        children: [
          OrbitTopBar(
            title: title,
            back: true,
            actions: [
              if (_selected.isNotEmpty)
                IconButton(
                  tooltip: 'Delete selected categories',
                  icon: const Icon(Icons.delete_outline, size: 20),
                  onPressed: () => _delete(list),
                ),
              if (_parentId != null)
                IconButton(
                  tooltip: 'Rename parent category',
                  icon: const Icon(Icons.edit_outlined, size: 20),
                  onPressed: () => _edit(s.categoryById[_parentId], null),
                ),
              PopupMenuButton<bool>(
                tooltip: 'Category options',
                icon: const Icon(Icons.more_vert, size: 20),
                onSelected: (v) => setState(() => _showArchived = v),
                itemBuilder: (_) => [
                  PopupMenuItem(
                    value: !_showArchived,
                    child: Text(
                      _showArchived ? 'Hide deleted' : 'Show deleted',
                    ),
                  ),
                ],
              ),
              IconButton(
                tooltip: 'Add category',
                icon: const Icon(Icons.add, size: 20),
                onPressed: () => _edit(null, _parentId),
              ),
            ],
          ),
          if (_parentId == null)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 23),
              child: SizedBox(
                height: 50,
                child: Row(
                  children: [
                    const Expanded(
                      child: Text(
                        'Subcategory',
                        style: TextStyle(fontSize: 14, height: 19 / 14),
                      ),
                    ),
                    OrbitSwitch(
                      checked: s.settings.subcategories,
                      onChange: (value) => store.updateSettings(
                        s.settings.copyWith(subcategories: value),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          SizedBox(height: _parentId == null ? 11 : 10),
          Expanded(
            child: ListView.builder(
              padding: EdgeInsets.zero,
              itemCount: list.length,
              itemBuilder: (context, i) {
                final category = list[i];
                final subs = _parentId == null && s.settings.subcategories
                    ? sortedStable(
                        s.pickableCategories(widget.type).where((c) => c.parentId == category.id),
                        (a, b) => a.sortOrder.compareTo(b.sortOrder),
                      )
                    : <Category>[];
                return ManagementRow(
                  key: ValueKey(category.id),
                  title:
                      '${category.name}${subs.isNotEmpty ? ' (${subs.length})' : ''}${category.archived ? ' (deleted)' : ''}',
                  subtitle: subs.isEmpty ? null : subs.map((c) => c.name).join(', '),
                  checked: _selected.contains(category.id),
                  onCheck: () => setState(() {
                    if (!_selected.remove(category.id)) {
                      _selected.add(category.id);
                    }
                  }),
                  onOpen: () {
                    if (category.archived) {
                      store.saveCategory(category.copyWith(archived: false));
                    } else if (_parentId == null && s.settings.subcategories) {
                      setState(() {
                        _parentId = category.id;
                        _selected.clear();
                      });
                    } else {
                      _edit(category, category.parentId);
                    }
                  },
                  onEdit: () => _edit(category, category.parentId),
                  onMove: (d) => _move(list, i, d),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
