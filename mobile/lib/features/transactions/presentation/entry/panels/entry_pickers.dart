// F3 PLAN §14 (owner, 3 Dec 2026): the 0.5 bottom panels of the entry form, restored — the keypad with its
// currency strip, the two-column category picker and the account picker with its grid toggle. Colours come
// from the theme (dark = the 0.5 palette); the keypad edits F1's AmountController, so ORB-009 stays fixed.
import 'package:flutter/material.dart';
import 'package:orbit/core/design_system/design_system.dart';
import 'package:orbit/core/theme/theme.dart' show OrbitText;
import 'package:orbit/shared/ledger/domain/ledger_view.dart';
import 'package:orbit/shared/ledger/domain/models.dart';

/// The 0.5 16 sp panel title and currency symbols; fixed here so a shared text-theme change does not shrink them.
final _title = OrbitText.scaled(OrbitText.row, 16 / 14);

/// Title row of a bottom panel: title, extra icons, Close (0.5).
class EntryPanelHeader extends StatelessWidget {
  const EntryPanelHeader({super.key, required this.title, required this.onClose, this.extra = const []});

  final String title;
  final VoidCallback onClose;
  final List<Widget> extra;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      color: scheme.surfaceContainerHighest,
      padding: const EdgeInsetsDirectional.only(start: 20),
      constraints: const BoxConstraints(minHeight: OrbitDimensions.touchTarget),
      child: Row(
        children: [
          Expanded(
            child: Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: _title.copyWith(color: scheme.onSurface),
            ),
          ),
          ...extra,
          EntryPanelIcon(icon: Icons.close, tooltip: 'Close', onPressed: onClose),
        ],
      ),
    );
  }
}

/// A 48 dp icon button with the 0.5 20 dp glyph.
class EntryPanelIcon extends StatelessWidget {
  const EntryPanelIcon({super.key, required this.icon, required this.tooltip, required this.onPressed, this.color});

  final IconData icon;
  final String tooltip;
  final VoidCallback? onPressed;
  final Color? color;

  @override
  Widget build(BuildContext context) => IconButton(
    tooltip: tooltip,
    iconSize: 20,
    color: color ?? Theme.of(context).colorScheme.onSurface,
    constraints: const BoxConstraints(minWidth: OrbitDimensions.touchTarget, minHeight: OrbitDimensions.touchTarget),
    icon: Icon(icon),
    onPressed: onPressed,
  );
}

/// Currency strip, keypad and calculator (0.5 layout) over [controller].
///
/// Each mount calls [AmountController.open], so a saved amount is pristine again: the first digit replaces it
/// and the first ⌫ clears it (ORB-009).
class AmountPad extends StatefulWidget {
  const AmountPad({
    super.key,
    required this.controller,
    required this.currencies,
    required this.selected,
    required this.onDone,
    required this.onClose,
    this.onCurrency,
    this.title = 'Amount',
    this.accent,
    this.allowNegative = true,
  });

  final AmountController controller;

  /// (code, symbol); the strip and the currency button show only when there is a choice.
  final List<(String, String)> currencies;
  final String selected;
  final ValueChanged<String>? onCurrency;
  final VoidCallback onDone, onClose;
  final String title;

  /// The entry type's colour: the Done key (F9 L4).
  final Color? accent;
  final bool allowNegative;

  @override
  State<AmountPad> createState() => _AmountPadState();
}

class _AmountPadState extends State<AmountPad> {
  bool _calc = false;

  static const _labels = {
    '⌫': 'Delete',
    '±': 'Change sign',
    '−': 'Minus',
    '+': 'Plus',
    '×': 'Times',
    '÷': 'Divide by',
    '=': 'Equals',
    'C': 'Clear',
    '.': 'Decimal point',
    'calc': 'Calculator',
    '00': 'Double zero',
  };

  @override
  void initState() {
    super.initState();
    widget.controller.open();
  }

  @override
  void didUpdateWidget(covariant AmountPad oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.controller, widget.controller)) widget.controller.open();
  }

  void _press(String key) {
    switch (key) {
      case 'Done':
        setState(() => _calc = false);
        widget.controller.commit();
        widget.onDone();
      case 'calc':
        setState(() => _calc = true);
      case '=':
        widget.controller.key('=', calculator: true);
        setState(() => _calc = false);
      default:
        widget.controller.key(!_calc && key == '−' ? '±' : key, calculator: _calc);
    }
  }

  Future<void> _currencyDialog() async {
    final picked = await showOrbitDialog<String>(
      context,
      builder: (c) => AlertDialog(
        title: const Text('Currency'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final (code, sym) in widget.currencies)
                ListTile(
                  title: Text(
                    '$sym  $code',
                    style: OrbitText.row.copyWith(
                      color: code == widget.selected
                          ? Theme.of(c).colorScheme.primary
                          : Theme.of(c).colorScheme.onSurface,
                    ),
                  ),
                  onTap: () => Navigator.pop(c, code),
                ),
            ],
          ),
        ),
      ),
    );
    if (picked != null) widget.onCurrency?.call(picked);
  }

  Widget _key(String k, {double height = OrbitDimensions.keypadKey}) {
    final scheme = Theme.of(context).colorScheme;
    final done = k == 'Done';
    final enabled = !(k == '−' && !_calc && !widget.allowNegative);
    final foreground = done ? scheme.onPrimary : (enabled ? scheme.onSurface : scheme.onSurfaceVariant);
    // F9 L4: keys sit flush, divided by hairlines; Done in the entry type's colour.
    return Expanded(
      child: DecoratedBox(
        position: DecorationPosition.foreground,
        decoration: BoxDecoration(border: Border.all(color: scheme.outlineVariant, width: 0.25)),
        child: Material(
          color: done ? (widget.accent ?? scheme.primary) : scheme.surfaceContainer,
          child: InkWell(
            onTap: enabled ? () => _press(k) : null,
            child: Semantics(
              button: true,
              enabled: enabled,
              label: k == '−' && !_calc ? _labels['±'] : _labels[k] ?? k,
              excludeSemantics: true,
              child: SizedBox(
                height: height,
                child: Center(
                  child: switch (k) {
                    '⌫' => Icon(Icons.backspace_outlined, color: foreground),
                    'calc' => Icon(Icons.calculate_outlined, color: foreground),
                    _ => FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        k,
                        style: OrbitText.keypad.copyWith(
                          color: foreground,
                          fontWeight: done ? FontWeight.w600 : FontWeight.normal,
                        ),
                      ),
                    ),
                  },
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final switchable = widget.onCurrency != null && widget.currencies.length > 1;
    final rows = _calc
        ? const [
            ['7', '8', '9', '÷'],
            ['4', '5', '6', '×'],
            ['1', '2', '3', '−'],
            ['0', '.', '=', '+'],
          ]
        : const [
            ['1', '2', '3', '⌫'],
            ['4', '5', '6', '−'],
            ['7', '8', '9', 'calc'],
            ['00', '0', '.', 'Done'],
          ];
    return ColoredBox(
      color: scheme.surfaceContainer,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          EntryPanelHeader(
            title: widget.title,
            onClose: widget.onClose,
            extra: [
              if (switchable) EntryPanelIcon(icon: Icons.language, tooltip: 'Currencies', onPressed: _currencyDialog),
            ],
          ),
          if (switchable)
            ColoredBox(
              color: scheme.surfaceContainerHigh,
              child: SizedBox(
                height: OrbitDimensions.touchTarget,
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  children: [
                    for (final (code, sym) in widget.currencies)
                      Semantics(
                        button: true,
                        selected: code == widget.selected,
                        label: code,
                        excludeSemantics: true,
                        child: InkWell(
                          onTap: () => widget.onCurrency!(code),
                          child: Container(
                            width: 50,
                            margin: const EdgeInsetsDirectional.only(end: 5),
                            color: code == widget.selected ? scheme.primaryContainer : Colors.transparent,
                            alignment: Alignment.center,
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Text(
                                sym,
                                style: _title.copyWith(
                                  color: code == widget.selected ? scheme.onPrimaryContainer : scheme.onSurface,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          for (final row in rows) Row(children: [for (final k in row) _key(k)]),
          if (_calc)
            Row(
              children: [
                for (final k in ['C', '⌫', 'Done']) _key(k, height: OrbitDimensions.touchTarget),
              ],
            ),
        ],
      ),
    );
  }
}

/// One cell of the category / account panels: a list row, or a grid block (0.5). The selected cell uses the
/// theme's `primaryContainer` pair, whose contrast does not change with the entry type (D-F3-13).
Widget _cell(
  BuildContext context, {
  required String label,
  required bool selected,
  required VoidCallback onTap,
  double height = 50,
  bool grid = false,
  bool chevron = false,
}) {
  final scheme = Theme.of(context).colorScheme;
  return Material(
    color: selected ? scheme.primaryContainer : Colors.transparent,
    child: InkWell(
      onTap: onTap,
      child: Semantics(
        selected: selected,
        button: true,
        child: Container(
          constraints: BoxConstraints(minHeight: height),
          padding: EdgeInsets.symmetric(horizontal: grid ? 6 : 16, vertical: 4),
          decoration: grid
              ? BoxDecoration(border: Border.all(color: scheme.outlineVariant, width: 0.5))
              : BoxDecoration(
                  border: Border(bottom: BorderSide(color: scheme.outlineVariant, width: 0.5)),
                ),
          alignment: grid ? Alignment.center : AlignmentDirectional.centerStart,
          child: Row(
            mainAxisAlignment: grid ? MainAxisAlignment.center : MainAxisAlignment.start,
            children: [
              // List rows: the label takes the width so a chevron sits at the right edge (F9 L2).
              Flexible(
                fit: grid ? FlexFit.loose : FlexFit.tight,
                child: Text(
                  label,
                  maxLines: grid ? 2 : 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: grid ? TextAlign.center : TextAlign.start,
                  style: OrbitText.row.copyWith(color: selected ? scheme.onPrimaryContainer : scheme.onSurface),
                ),
              ),
              if (chevron) Icon(Icons.chevron_right, size: 18, color: scheme.onSurfaceVariant),
            ],
          ),
        ),
      ),
    ),
  );
}

Widget _grid<T>(List<T> items, Widget Function(T) cell) => ListView(
  padding: EdgeInsets.zero,
  children: [
    for (var i = 0; i < items.length; i += 3)
      Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (var j = i; j < i + 3; j++) Expanded(child: j < items.length ? cell(items[j]) : const SizedBox()),
        ],
      ),
  ],
);

Widget _columns(BuildContext context, List<Widget> left, List<Widget> right) => Row(
  crossAxisAlignment: CrossAxisAlignment.stretch,
  children: [
    Expanded(
      child: ListView(padding: EdgeInsets.zero, children: left),
    ),
    VerticalDivider(width: 0.5, thickness: 0.5, color: Theme.of(context).colorScheme.outlineVariant),
    Expanded(
      child: ListView(padding: EdgeInsets.zero, children: right),
    ),
  ],
);

/// Groups on the left and their categories on the right; a three-column grid without subcategories (0.5).
class CategoryPanel extends StatefulWidget {
  const CategoryPanel({
    super.key,
    required this.s,
    required this.categories,
    required this.selected,
    required this.onClose,
    required this.onEdit,
    required this.onPick,
  });

  final LedgerView s;

  /// The pickable categories for the entry's type, with an archived current choice.
  final List<Category> categories;
  final String? selected;
  final VoidCallback onClose, onEdit;
  final ValueChanged<String> onPick;

  @override
  State<CategoryPanel> createState() => _CategoryPanelState();
}

class _CategoryPanelState extends State<CategoryPanel> {
  late String? _open = widget.s.topCategory(widget.selected)?.id;

  @override
  Widget build(BuildContext context) {
    final categories = widget.categories, selected = widget.selected;
    final parents = [
      for (final c in categories)
        if (c.parentId == null) c,
    ];
    final Widget body;
    if (!widget.s.settings.subcategories) {
      body = _grid<Category>(
        parents,
        (c) => _cell(
          context,
          label: c.name,
          selected: c.id == selected,
          height: 59,
          grid: true,
          onTap: () => widget.onPick(c.id),
        ),
      );
    } else {
      body = _columns(
        context,
        [
          for (final p in parents)
            () {
              final hasSubs = categories.any((c) => c.parentId == p.id);
              return _cell(
                context,
                label: p.name,
                selected: _open == p.id || (!hasSubs && p.id == selected),
                chevron: hasSubs,
                onTap: () => hasSubs ? setState(() => _open = p.id) : widget.onPick(p.id),
              );
            }(),
        ],
        [
          for (final c in categories)
            if (c.parentId != null && c.parentId == _open)
              _cell(context, label: c.name, selected: c.id == selected, onTap: () => widget.onPick(c.id)),
        ],
      );
    }
    return Column(
      children: [
        EntryPanelHeader(
          title: 'Category',
          onClose: widget.onClose,
          extra: [EntryPanelIcon(icon: Icons.edit_outlined, tooltip: 'Edit categories', onPressed: widget.onEdit)],
        ),
        Expanded(child: body),
      ],
    );
  }
}

/// Accounts by group in two columns, or a three-column grid (0.5 toggle). With no accounts it offers to add
/// one (BASELINE §1, F8).
class AccountPanel extends StatefulWidget {
  const AccountPanel({
    super.key,
    required this.s,
    required this.title,
    required this.selected,
    required this.onClose,
    required this.onEdit,
    required this.onGrouped,
    required this.onPick,
    required this.empty,
  });

  final LedgerView s;
  final String title;
  final String? selected;
  final VoidCallback onClose, onEdit;
  final ValueChanged<bool> onGrouped;
  final ValueChanged<String> onPick;

  /// Shown instead of the lists when there are no accounts to choose.
  final Widget empty;

  @override
  State<AccountPanel> createState() => _AccountPanelState();
}

class _AccountPanelState extends State<AccountPanel> {
  String? _group;

  @override
  Widget build(BuildContext context) {
    final s = widget.s, selected = widget.selected;
    final visible = [
      for (final g in s.groups)
        for (final a in s.liveAccounts)
          if (a.groupId == g.id && (!a.hidden || a.id == selected)) a,
    ];
    final grouped = s.settings.accountPickerGrouped;
    _group ??= s.accountById[selected]?.groupId ?? visible.firstOrNull?.groupId;
    final shown = visible.any((a) => a.groupId == _group) ? _group : visible.firstOrNull?.groupId;
    final Widget body;
    if (visible.isEmpty) {
      body = SingleChildScrollView(child: widget.empty);
    } else if (grouped) {
      body = _columns(
        context,
        [
          for (final g in s.groups)
            if (visible.any((a) => a.groupId == g.id))
              _cell(
                context,
                label: g.name,
                selected: shown == g.id,
                chevron: true,
                onTap: () => setState(() => _group = g.id),
              ),
        ],
        [
          for (final a in visible)
            if (a.groupId == shown)
              _cell(context, label: a.name, selected: a.id == selected, onTap: () => widget.onPick(a.id)),
        ],
      );
    } else {
      body = _grid<Account>(
        visible,
        (a) => _cell(
          context,
          label: a.name,
          selected: a.id == selected,
          height: 60,
          grid: true,
          onTap: () => widget.onPick(a.id),
        ),
      );
    }
    return Column(
      children: [
        EntryPanelHeader(
          title: widget.title,
          onClose: widget.onClose,
          extra: [
            if (visible.isNotEmpty)
              EntryPanelIcon(
                icon: Icons.view_module_outlined,
                tooltip: grouped ? 'Show account blocks' : 'Group by account group',
                onPressed: () => widget.onGrouped(!grouped),
              ),
            EntryPanelIcon(icon: Icons.edit_outlined, tooltip: 'Edit accounts', onPressed: widget.onEdit),
          ],
        ),
        Expanded(child: body),
      ],
    );
  }
}
