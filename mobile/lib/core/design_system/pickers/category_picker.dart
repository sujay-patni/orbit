import 'package:flutter/material.dart';
import 'package:orbit/core/design_system/display/orbit_list_row.dart';
import 'package:orbit/core/design_system/pickers/orbit_picker_sheet.dart';
import 'package:orbit/core/design_system/pickers/orbit_sheet.dart';
import 'package:orbit/core/design_system/pickers/orbit_two_level_picker.dart';
import 'package:orbit/core/design_system/pickers/selectors.dart' show PickerEmpty;
import 'package:orbit/core/theme/theme.dart';

/// A category as the picker sees it. [groupId] is the parent category; null for a group (top level).
@immutable
class CategoryOption {
  const CategoryOption({required this.id, required this.name, this.groupId, this.archived = false});

  final String id;
  final String name;
  final String? groupId;
  final bool archived;
}

/// "Food › Groceries" for a child category, "Gifts" for a top-level one, '' when [id] is unknown.
String categoryPath(List<CategoryOption> all, String id, {String separator = ' › '}) {
  final byId = {for (final c in all) c.id: c};
  final category = byId[id];
  if (category == null) return '';
  final group = category.groupId == null ? null : byId[category.groupId];
  return group == null ? category.name : '${group.name}$separator${category.name}';
}

/// Shows the category picker in a modal sheet and returns the picked category id.
///
/// Outside Add expense this is the two-level layout (DESIGN-OVERHAUL §3.7): group chips, then that group's
/// categories, with type-to-filter. Add expense keeps its own panels (F3).
Future<String?> showCategoryPicker(
  BuildContext context, {
  required List<CategoryOption> categories,
  List<String> recentIds = const [],
  String? selectedId,
  VoidCallback? onEditCategories,
  bool grouped = true,
  String title = 'Category',
}) => showOrbitPickerSheet<String>(
  context,
  tall: true,
  builder: (context, select, close) => OrbitTwoLevelPicker<String>(
    title: title,
    groups: categoryPickerGroups(categories, recentIds: recentIds, selectedId: selectedId, grouped: grouped),
    selected: selectedId,
    initialGroup: selectedId == null ? recentLabel : null,
    empty: const PickerEmpty(title: 'No categories yet'),
    onSelect: select,
    onClose: close,
    actions: [
      if (onEditCategories != null)
        IconButton(tooltip: 'Edit categories', icon: const Icon(Icons.edit_outlined), onPressed: onEditCategories),
    ],
  ),
);

/// The chip of up to [CategoryPickerBody.maxRecents] recent categories, first when there are any.
const recentLabel = 'Recent';

/// Categories as picker groups: "Recent" first, then each group with its categories. A group without
/// categories is itself a category and is its own only item. Archived categories are hidden except the
/// current selection. With [grouped] false, the top-level categories form one group.
List<PickerGroup<String>> categoryPickerGroups(
  List<CategoryOption> categories, {
  List<String> recentIds = const [],
  String? selectedId,
  bool grouped = true,
}) {
  bool visible(CategoryOption c) => !c.archived || c.id == selectedId;
  final byId = {for (final c in categories) c.id: c};
  final tops = [
    for (final c in categories)
      if (c.groupId == null) c,
  ];
  List<CategoryOption> children(String id) => [
    for (final c in categories)
      if (c.groupId == id && visible(c)) c,
  ];
  final recents = [
    for (final id in recentIds.take(CategoryPickerBody.maxRecents))
      if (byId[id] case final c? when visible(c)) c,
  ];
  PickerItem<String> item(CategoryOption c, {bool path = false}) => PickerItem(
    value: c.id,
    label: c.name,
    supporting: path && c.groupId != null ? byId[c.groupId]?.name : null,
  );
  if (!grouped) {
    return [
      PickerGroup(
        label: 'Categories',
        items: [
          for (final c in tops)
            if (visible(c)) item(c),
        ],
      ),
    ];
  }
  return [
    if (recents.isNotEmpty) PickerGroup(label: recentLabel, items: [for (final c in recents) item(c, path: true)]),
    for (final top in tops)
      if (children(top.id) case final kids when kids.isNotEmpty)
        PickerGroup(label: top.name, items: [for (final c in kids) item(c)])
      else if (visible(top))
        PickerGroup(label: top.name, items: [item(top)]),
  ];
}

/// Two steps in one surface, Group → Category, with up to six recents on top (D3 C1, D4).
///
/// - A group with no categories is itself a category and is picked in one tap; a group with one category
///   picks that category in one tap.
/// - Opening with a selection inside a group starts at that group's categories; Back returns to the groups.
/// - Archived categories are hidden except the current selection.
/// - With [grouped] false (the "subcategories off" setting) the top-level categories show as a flat grid.
class CategoryPickerBody extends StatefulWidget {
  const CategoryPickerBody({
    super.key,
    required this.categories,
    required this.onSelect,
    required this.onClose,
    this.recentIds = const [],
    this.selectedId,
    this.onEditCategories,
    this.grouped = true,
    this.title = 'Category',
  });

  final List<CategoryOption> categories;

  /// Newest first, as the feature derives them from recent entries of the same type.
  final List<String> recentIds;
  final String? selectedId;
  final ValueChanged<String> onSelect;
  final VoidCallback onClose;
  final VoidCallback? onEditCategories;
  final bool grouped;
  final String title;

  static const maxRecents = 6;

  @override
  State<CategoryPickerBody> createState() => _CategoryPickerBodyState();
}

class _CategoryPickerBodyState extends State<CategoryPickerBody> {
  String? _groupId;

  bool _visible(CategoryOption c) => !c.archived || c.id == widget.selectedId;

  Map<String, CategoryOption> get _byId => {for (final c in widget.categories) c.id: c};

  List<CategoryOption> get _groups => [
    for (final c in widget.categories)
      if (c.groupId == null && (_visible(c) || _children(c.id).isNotEmpty)) c,
  ];

  List<CategoryOption> _children(String groupId) => [
    for (final c in widget.categories)
      if (c.groupId == groupId && _visible(c)) c,
  ];

  @override
  void initState() {
    super.initState();
    final selected = _byId[widget.selectedId];
    final group = selected?.groupId;
    if (widget.grouped && group != null && _children(group).length > 1) _groupId = group;
  }

  void _openGroup(CategoryOption group) {
    final children = _children(group.id);
    if (children.isEmpty) return widget.onSelect(group.id);
    if (children.length == 1) return widget.onSelect(children.single.id);
    setState(() => _groupId = group.id);
  }

  @override
  Widget build(BuildContext context) {
    final group = _byId[_groupId];
    final edit = widget.onEditCategories == null
        ? const <Widget>[]
        : [
            IconButton(
              tooltip: 'Edit categories',
              icon: const Icon(Icons.edit_outlined),
              onPressed: widget.onEditCategories,
            ),
          ];
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        OrbitSheetHeader(
          title: group?.name ?? widget.title,
          onBack: group == null ? null : () => setState(() => _groupId = null),
          onClose: widget.onClose,
          actions: edit,
        ),
        Flexible(
          child: switch ((widget.grouped, group)) {
            (false, _) => _flatGrid(context),
            (true, null) => _groupList(context),
            (true, final CategoryOption g) => _categoryList(g),
          },
        ),
      ],
    );
  }

  Widget _recents(BuildContext context) {
    final byId = _byId;
    final recents = [
      for (final id in widget.recentIds)
        if (byId[id] case final c? when _visible(c)) c,
    ].take(CategoryPickerBody.maxRecents).toList();
    if (recents.isEmpty) return const SizedBox.shrink();
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(OrbitSpacing.gutter, OrbitSpacing.xs, OrbitSpacing.gutter, OrbitSpacing.s),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Semantics(
            header: true,
            child: Text(
              'Recent',
              style: theme.textTheme.titleSmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
            ),
          ),
          const SizedBox(height: OrbitSpacing.xs),
          Wrap(
            spacing: OrbitSpacing.s,
            children: [
              for (final c in recents)
                ActionChip(
                  materialTapTargetSize: MaterialTapTargetSize.padded,
                  onPressed: () => widget.onSelect(c.id),
                  label: Text.rich(
                    TextSpan(
                      text: c.name,
                      children: [
                        if (byId[c.groupId] case final g?)
                          TextSpan(
                            text: ' · ${g.name}',
                            style: TextStyle(color: theme.colorScheme.onSurfaceVariant),
                          ),
                      ],
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _groupList(BuildContext context) => ListView(
    shrinkWrap: true,
    padding: EdgeInsets.zero,
    children: [
      _recents(context),
      for (final g in _groups)
        Builder(
          builder: (context) {
            final children = _children(g.id);
            final selectedHere = g.id == widget.selectedId || children.any((c) => c.id == widget.selectedId);
            return OrbitListRow(
              headline: g.name,
              selected: selectedHere && children.length <= 1,
              chevron: children.length > 1,
              onTap: () => _openGroup(g),
            );
          },
        ),
    ],
  );

  Widget _categoryList(CategoryOption group) => ListView(
    shrinkWrap: true,
    padding: EdgeInsets.zero,
    children: [
      for (final c in _children(group.id))
        OrbitListRow(headline: c.name, selected: c.id == widget.selectedId, onTap: () => widget.onSelect(c.id)),
    ],
  );

  Widget _flatGrid(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final items = [
      for (final c in widget.categories)
        if (c.groupId == null && _visible(c)) c,
    ];
    return GridView.count(
      shrinkWrap: true,
      crossAxisCount: 3,
      childAspectRatio: 2,
      padding: const EdgeInsets.all(OrbitSpacing.s),
      children: [
        for (final c in items)
          Semantics(
            button: true,
            selected: c.id == widget.selectedId,
            label: c.name,
            excludeSemantics: true,
            child: Material(
              color: c.id == widget.selectedId ? scheme.primaryContainer : Colors.transparent,
              shape: RoundedRectangleBorder(
                side: BorderSide(color: scheme.outlineVariant, width: 0.5),
                borderRadius: const BorderRadius.all(Radius.circular(OrbitRadius.small)),
              ),
              child: InkWell(
                onTap: () => widget.onSelect(c.id),
                child: Center(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: OrbitSpacing.xs),
                    child: Text(
                      c.name,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                        color: c.id == widget.selectedId ? scheme.onPrimaryContainer : scheme.onSurface,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}
