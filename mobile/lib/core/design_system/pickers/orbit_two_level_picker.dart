import 'package:flutter/material.dart';
import 'package:orbit/core/design_system/display/orbit_list_row.dart';
import 'package:orbit/core/design_system/inputs/orbit_chip_row.dart';
import 'package:orbit/core/design_system/pickers/orbit_sheet.dart';
import 'package:orbit/core/design_system/pickers/selectors.dart' show PickerEmpty;
import 'package:orbit/core/design_system/states.dart';
import 'package:orbit/core/theme/theme.dart';

/// One choice in an [OrbitTwoLevelPicker].
@immutable
class PickerItem<T> {
  const PickerItem({required this.value, required this.label, this.supporting, this.trailing});

  final T value;
  final String label;
  final String? supporting;
  final Widget? trailing;
}

/// A first-level group of [PickerItem]s (account group, category group, app, platform).
@immutable
class PickerGroup<T> {
  const PickerGroup({required this.label, required this.items});

  final String label;
  final List<PickerItem<T>> items;
}

/// Group first, then item, in one sheet (DESIGN-OVERHAUL §3.7, DO-4 (a)), so a long list is never one scroll.
///
/// - The header is a borderless search field. It is not autofocused, so the keyboard opens only when the
///   user taps it (§3.8). Typing filters across every group and bolds the matched characters.
/// - Level 1 is a row of group chips. The picker opens on the current item's group; "All" is offered only
///   when the whole list is short ([allUpTo]).
/// - Level 2 is that group's items as flat rows, at most 60 % of the screen tall.
/// - Six or fewer items in one group stay a plain list with a title instead of a search field.
class OrbitTwoLevelPicker<T> extends StatefulWidget {
  const OrbitTwoLevelPicker({
    super.key,
    required this.title,
    required this.groups,
    required this.onSelect,
    required this.onClose,
    this.selected,
    this.initialGroup,
    this.searchHint,
    this.allUpTo = 12,
    this.empty,
    this.actions = const [],
  });

  /// The sheet's name ("Account"); also the plain list's title and the search field's label.
  final String title;
  final List<PickerGroup<T>> groups;
  final ValueChanged<T> onSelect;
  final VoidCallback onClose;
  final T? selected;

  /// The group to open on when nothing is selected (for example "Recent"); otherwise the first group.
  final String? initialGroup;

  /// Defaults to "Search" plus [title] in lower case.
  final String? searchHint;

  /// Offer an "All" chip only when there are at most this many items in total.
  final int allUpTo;
  final PickerEmpty? empty;

  /// Extra header actions, for example "Edit categories".
  final List<Widget> actions;

  static const plainUpTo = 6;
  static const allLabel = 'All';

  @override
  State<OrbitTwoLevelPicker<T>> createState() => _OrbitTwoLevelPickerState<T>();
}

class _OrbitTwoLevelPickerState<T> extends State<OrbitTwoLevelPicker<T>> {
  final _query = TextEditingController();
  int? _groupIndex;

  List<PickerGroup<T>> get _groups => [
    for (final g in widget.groups)
      if (g.items.isNotEmpty) g,
  ];

  int get _total => _groups.fold(0, (n, g) => n + g.items.length);

  bool get _plain => _groups.length <= 1 && _total <= OrbitTwoLevelPicker.plainUpTo;

  bool get _offerAll => _groups.length > 1 && _total <= widget.allUpTo;

  @override
  void initState() {
    super.initState();
    final groups = _groups;
    // The recent-items shortcut precedes the regular group containing the same item.
    final current = widget.selected == null
        ? -1
        : groups.lastIndexWhere((g) => g.items.any((i) => i.value == widget.selected));
    final initial = groups.indexWhere((g) => g.label == widget.initialGroup);
    _groupIndex = current >= 0 ? current : (initial >= 0 ? initial : (_offerAll ? null : 0));
    _query.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  InlineSpan _highlight(String text, String query, TextStyle bold) {
    final at = text.toLowerCase().indexOf(query.toLowerCase());
    if (query.isEmpty || at < 0) return TextSpan(text: text);
    return TextSpan(
      children: [
        TextSpan(text: text.substring(0, at)),
        TextSpan(text: text.substring(at, at + query.length), style: bold),
        TextSpan(text: text.substring(at + query.length)),
      ],
    );
  }

  Widget _row(PickerItem<T> item, {required String group, bool showGroup = false, String query = ''}) {
    final supporting = [if (showGroup) group, ?item.supporting].join(' · ');
    return OrbitListRow(
      key: ValueKey<(String, Object?)>((group, item.value)),
      headline: item.label,
      headlineSpan: query.isEmpty ? null : _highlight(item.label, query, const TextStyle(fontWeight: FontWeight.w700)),
      supporting: supporting.isEmpty ? null : supporting,
      trailing: item.trailing,
      selected: item.value == widget.selected,
      onTap: () => widget.onSelect(item.value),
    );
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final groups = _groups;
    if (groups.isEmpty) {
      final empty = widget.empty ?? const PickerEmpty(title: 'Nothing to choose yet');
      return Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          OrbitSheetHeader(title: widget.title, onClose: widget.onClose, actions: widget.actions),
          EmptyState(
            compact: true,
            title: empty.title,
            message: empty.message,
            actionLabel: empty.actionLabel,
            onAction: empty.onAction,
          ),
        ],
      );
    }
    final listHeight = MediaQuery.sizeOf(context).height * 0.6;
    if (_plain) {
      return Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          OrbitSheetHeader(title: widget.title, onClose: widget.onClose, actions: widget.actions),
          ConstrainedBox(
            constraints: BoxConstraints(maxHeight: listHeight),
            child: ListView(
              shrinkWrap: true,
              padding: EdgeInsets.zero,
              children: [for (final item in groups.single.items) _row(item, group: groups.single.label)],
            ),
          ),
        ],
      );
    }
    final query = _query.text.trim();
    // Searching and "All" list each item once, even if it is also under "Recent".
    final seen = <T>{};
    final rows = query.isNotEmpty
        ? [
            for (final g in groups)
              for (final item in g.items)
                if (item.label.toLowerCase().contains(query.toLowerCase()) && seen.add(item.value))
                  _row(item, group: g.label, showGroup: groups.length > 1, query: query),
          ]
        : _groupIndex == null
        ? [
            for (final g in groups)
              for (final item in g.items)
                if (seen.add(item.value)) _row(item, group: g.label),
          ]
        : [
            for (final item in groups[_groupIndex!].items) _row(item, group: groups[_groupIndex!].label),
          ];
    final hint = widget.searchHint ?? 'Search ${widget.title.toLowerCase()}';
    final allLabel = groups.any((group) => group.label == OrbitTwoLevelPicker.allLabel)
        ? 'All groups'
        : OrbitTwoLevelPicker.allLabel;
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // The search field is the sheet's header (no boxed field).
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: OrbitSpacing.s),
            child: Row(
              children: [
                const SizedBox(width: OrbitSpacing.s),
                Icon(Icons.search, color: scheme.onSurfaceVariant),
                const SizedBox(width: OrbitSpacing.s),
                Expanded(
                  child: TextField(
                    controller: _query,
                    autofocus: false,
                    textInputAction: TextInputAction.search,
                    // Not dense: the theme's 48 dp minimum wraps the decorator, so a dense field drew its text
                    // at the top of that box. A non-dense field centres the text and hint in its own 48 dp
                    // container, in line with the search icon and the Close button. (Centred
                    // textAlignVertical pushes it to the bottom here, so keep the default.)
                    style: OrbitText.row.copyWith(color: scheme.onSurface),
                    decoration: InputDecoration(
                      hintText: hint,
                      border: InputBorder.none,
                      enabledBorder: InputBorder.none,
                      focusedBorder: InputBorder.none,
                      filled: false,
                      contentPadding: EdgeInsets.zero,
                    ),
                  ),
                ),
                if (query.isNotEmpty)
                  IconButton(tooltip: 'Clear search', icon: const Icon(Icons.clear), onPressed: _query.clear),
                ...widget.actions,
                IconButton(tooltip: 'Close', icon: const Icon(Icons.close), onPressed: widget.onClose),
              ],
            ),
          ),
          Divider(height: 1, thickness: 1, color: scheme.outlineVariant),
          if (query.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: OrbitSpacing.xs),
              child: OrbitChipRow<int?>(
                chips: [
                  if (_offerAll) OrbitChip(null, allLabel),
                  for (final (index, group) in groups.indexed) OrbitChip(index, group.label),
                ],
                selected: _groupIndex,
                onSelected: (index) => setState(() => _groupIndex = index),
              ),
            ),
          Flexible(
            child: ConstrainedBox(
              constraints: BoxConstraints(maxHeight: listHeight),
              child: rows.isEmpty
                  ? Padding(
                      padding: const EdgeInsets.all(OrbitSpacing.gutter),
                      child: Text('No match for "$query"', style: OrbitText.dim(context, OrbitText.row)),
                    )
                  : ListView(shrinkWrap: true, padding: EdgeInsets.zero, children: rows),
            ),
          ),
        ],
      ),
    );
  }
}
