import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart' show CustomSemanticsAction;
import 'package:orbit/core/design_system/components.dart';
import 'package:orbit/core/design_system/page_frame.dart';
import 'package:orbit/core/theme/theme.dart';
import 'package:orbit/features/home/presentation/home_catalogue.dart';
import 'package:orbit/features/home/presentation/home_layout.dart';
import 'package:orbit/shared/ledger/data/ledger_store.dart';
import 'package:orbit/shared/ledger/presentation/ledger_scope.dart';

/// Edit Home (route `home/edit`): show / hide and order cards, choose up to 4 quick actions, restore the
/// default layout. Changes are kept on screen and saved once, when the screen closes, and only if
/// something changed: a settings save also reloads the ledger (PLAN section 5).
class HomeEditScreen extends StatefulWidget {
  HomeEditScreen({
    super.key,
    List<HomeCatalogueCard>? cards,
    List<HomeQuickActionEntry>? actions,
  }) : cards = cards ?? HomeCatalogue.cards,
       actions = actions ?? HomeCatalogue.actions;
  final List<HomeCatalogueCard> cards;
  final List<HomeQuickActionEntry> actions;
  @override
  State<HomeEditScreen> createState() => _HomeEditScreenState();
}

class _HomeEditScreenState extends State<HomeEditScreen> {
  LedgerStore? _store;
  late String _initial;
  late int _generation;
  late List<HomeCardPlacement> _cards;
  late List<String> _actions;
  Set<String> _offered = const {};

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_store != null) return;
    _store = LedgerScope.read(context);
    _generation = _store!.runtime.datasetGeneration.value;
    _load(HomeLayout.decode(_store!.runtime.settings.value.homeLayout));
    // Compare the effective draft, not its stored spelling: visiting Home must not normalize a
    // layout with removed/unknown ids or malformed text and trigger a settings write.
    _initial = _encoded;
  }

  void _load(HomeLayout layout) {
    _offered = layout.offered;
    _cards = layout.resolve(widget.cards);
    _actions = [
      for (final a in layout.resolveActions(widget.actions)) a.action.id,
    ];
  }

  /// '' when the result is the default layout, so "Restore default" stores nothing.
  String get _encoded {
    final layout = HomeLayout.fromPlacements(_cards, _actions, offered: _offered);
    final def = HomeLayout.fromPlacements(
      HomeLayout.empty.resolve(widget.cards),
      [
        for (final a in HomeLayout.empty.resolveActions(widget.actions)) a.action.id,
      ],
      offered: _offered,
    );
    return layout == def ? '' : layout.encode();
  }

  @override
  void dispose() {
    final store = _store!;
    final text = _encoded;
    if (text != _initial) {
      // After this frame: the settings notifier must not fire while the tree is being torn down.
      scheduleMicrotask(() {
        // Keep other settings changed during the visit; never apply an old draft after restore.
        final runtime = store.runtime;
        final settings = runtime.settings.value;
        if (runtime.datasetGeneration.value == _generation && text != settings.homeLayout) {
          unawaited(store.updateSettings(settings.copyWith(homeLayout: text)));
        }
      });
    }
    super.dispose();
  }

  void _move(int i, int by) {
    final j = i + by;
    if (j < 0 || j >= _cards.length) return;
    setState(() => _cards.insert(j, _cards.removeAt(i)));
  }

  void _moveAction(int i, int by) {
    final j = i + by;
    if (j < 0 || j >= _actions.length) return;
    setState(() => _actions.insert(j, _actions.removeAt(i)));
  }

  // onReorderItem: [to] is already adjusted for the removed item.
  void _reorderCards(int from, int to) => setState(() => _cards.insert(to, _cards.removeAt(from)));
  void _reorderActions(int from, int to) => setState(() => _actions.insert(to, _actions.removeAt(from)));

  Future<void> _restore() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Restore default layout?'),
        content: const Text(
          'Cards and quick actions go back to the default. No data changes.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Restore'),
          ),
        ],
      ),
    );
    if (ok == true && mounted) setState(() => _load(HomeLayout.empty));
  }

  @override
  Widget build(BuildContext context) {
    final byAction = {for (final a in widget.actions) a.action.id: a.action};
    final unchosen = [
      for (final a in widget.actions)
        if (!_actions.contains(a.action.id)) a.action,
    ];
    final full = _actions.length >= HomeLayout.maxActions;
    return PageFrame(
      route: 'home/edit',
      child: Column(
        children: [
          const OrbitTopBar(title: 'Edit Home', back: true),
          Expanded(
            child: ListView(
              key: const PageStorageKey('home.edit'),
              children: [
                const _Heading(
                  'Cards',
                  'Summary and Needs attention always stay at the top.',
                ),
                ReorderableListView(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  buildDefaultDragHandles: false,
                  onReorderItem: _reorderCards,
                  children: [
                    for (final (i, p) in _cards.indexed)
                      _EditRow(
                        key: ValueKey('card:${p.card.id}'),
                        title: p.card.title,
                        leading: _handle(i, p.card.title),
                        trailing: OrbitSwitch(
                          checked: p.shown,
                          onChange: (v) => setState(() => _cards[i] = p.withShown(v)),
                        ),
                        onUp: i > 0 ? () => _move(i, -1) : null,
                        onDown: i < _cards.length - 1 ? () => _move(i, 1) : null,
                      ),
                  ],
                ),
                const _Heading(
                  'Quick actions',
                  'Up to 4 buttons under the Summary.',
                ),
                ReorderableListView(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  buildDefaultDragHandles: false,
                  onReorderItem: _reorderActions,
                  children: [
                    for (final (i, id) in _actions.indexed)
                      _EditRow(
                        key: ValueKey('action:$id'),
                        title: byAction[id]!.label,
                        leading: _handle(i, byAction[id]!.label),
                        trailing: OrbitIconButton(
                          icon: Icons.remove_circle_outline,
                          description: 'Remove ${byAction[id]!.label}',
                          onClick: () => setState(() => _actions.removeAt(i)),
                        ),
                        onUp: i > 0 ? () => _moveAction(i, -1) : null,
                        onDown: i < _actions.length - 1 ? () => _moveAction(i, 1) : null,
                      ),
                  ],
                ),
                for (final a in unchosen)
                  _EditRow(
                    key: ValueKey('add:${a.id}'),
                    title: a.label,
                    leading: Icon(
                      a.icon,
                      size: 20,
                      color: OrbitTokens.of(context).disabledContent,
                    ),
                    trailing: OrbitIconButton(
                      icon: Icons.add_circle_outline,
                      description: 'Add ${a.label}',
                      enabled: !full,
                      onClick: () => setState(() => _actions.add(a.id)),
                    ),
                  ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(15, 16, 15, 24),
                  child: OutlinedButton(
                    onPressed: _restore,
                    child: const Text('Restore default layout'),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _handle(int index, String title) => ReorderableDragStartListener(
    index: index,
    child: Tooltip(
      message: 'Drag to move $title',
      child: SizedBox(
        width: 48,
        height: 48,
        child: Icon(Icons.drag_handle, size: 20, color: Theme.of(context).colorScheme.onSurfaceVariant),
      ),
    ),
  );
}

class _Heading extends StatelessWidget {
  const _Heading(this.title, this.detail);
  final String title, detail;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(15, 16, 15, 6),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Semantics(
          header: true,
          child: Text(
            title,
            style: OrbitText.row.copyWith(color: Theme.of(context).colorScheme.primary),
          ),
        ),
        Text(
          detail,
          style: OrbitText.dim(context, OrbitText.caption),
        ),
      ],
    ),
  );
}

/// Title, its control, and Move up / Move down (buttons and accessibility actions, so TalkBack can move too).
/// Gap for F9: `ManagementRow` always shows a pencil and keeps its drag handle private.
class _EditRow extends StatelessWidget {
  const _EditRow({
    super.key,
    required this.title,
    required this.trailing,
    this.leading,
    this.onUp,
    this.onDown,
  });
  final String title;
  final Widget trailing;
  final Widget? leading;
  final VoidCallback? onUp, onDown;
  @override
  // Its own node with separate children: the row's title and its buttons stay separate for TalkBack.
  Widget build(BuildContext context) => Semantics(
    container: true,
    explicitChildNodes: true,
    customSemanticsActions: {
      CustomSemanticsAction(label: 'Move $title up'): ?onUp,
      CustomSemanticsAction(label: 'Move $title down'): ?onDown,
    },
    child: ConstrainedBox(
      constraints: const BoxConstraints(minHeight: OrbitDimensions.touchTarget),
      child: Row(
        children: [
          SizedBox(width: 48, child: Center(child: leading)),
          Expanded(
            child: Text(
              title,
              style: OrbitText.on(context, OrbitText.row),
            ),
          ),
          trailing,
          if (onUp != null || onDown != null) ...[
            OrbitIconButton(
              icon: Icons.arrow_upward,
              description: 'Move $title up',
              enabled: onUp != null,
              onClick: onUp ?? () {},
            ),
            OrbitIconButton(
              icon: Icons.arrow_downward,
              description: 'Move $title down',
              enabled: onDown != null,
              onClick: onDown ?? () {},
            ),
          ] else
            const SizedBox(width: 96),
        ],
      ),
    ),
  );
}
