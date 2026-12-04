// F3 PLAN §14: the 0.5 buttons. A new entry has Save and Continue; a saved entry has Delete · Copy · Bookmark and
// each feature action (Split this expense…, Link to goal) as a full-width outlined button.
import 'package:flutter/material.dart';
import 'package:orbit/core/design_system/design_system.dart';
import 'package:orbit/core/theme/theme.dart' show OrbitText;
import 'package:orbit/shared/ledger/data/entry_extensions.dart' show EditorAction;

/// The 0.5 button height; padded to a 48 dp target (D-F3-12).
const _buttonHeight = 45.0;

final _label = OrbitText.scaled(OrbitText.row, 15 / 14);

ButtonStyle _shape(ButtonStyle base) => base.copyWith(
  minimumSize: const WidgetStatePropertyAll(Size.fromHeight(_buttonHeight)),
  tapTargetSize: MaterialTapTargetSize.padded,
  shape: WidgetStatePropertyAll(RoundedRectangleBorder(borderRadius: BorderRadius.circular(6))),
);

class _Outlined extends StatelessWidget {
  const _Outlined(this.label, this.onTap, {this.icon});

  final String label;
  final VoidCallback? onTap;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return OutlinedButton(
      onPressed: onTap,
      style: _shape(
        OutlinedButton.styleFrom(
          padding: const EdgeInsets.symmetric(horizontal: OrbitSpacing.xs),
          foregroundColor: scheme.onSurface,
          side: BorderSide(color: scheme.outline),
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[Icon(icon, size: 20), const SizedBox(width: 6)],
          Flexible(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(label, maxLines: 1, style: _label),
            ),
          ),
        ],
      ),
    );
  }
}

/// Save (primary) and, for a new entry, Continue (save and start the next).
class EntryActions extends StatelessWidget {
  const EntryActions({super.key, required this.busy, required this.onSave, this.onContinue});

  final bool busy;
  final VoidCallback onSave;

  /// Null hides Continue (saved entries and repeat templates).
  final VoidCallback? onContinue;

  @override
  Widget build(BuildContext context) {
    final save = FilledButton(
      onPressed: busy ? null : onSave,
      style: _shape(FilledButton.styleFrom()),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (busy) ...[
            const SizedBox.square(
              dimension: OrbitSpacing.l,
              child: CircularProgressIndicator(strokeWidth: 2, semanticsLabel: 'Saving'),
            ),
            const SizedBox(width: OrbitSpacing.s),
          ],
          Flexible(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text('Save', maxLines: 1, style: _label),
            ),
          ),
        ],
      ),
    );
    if (onContinue == null) return save;
    return Row(
      children: [
        Expanded(flex: 26, child: save),
        const SizedBox(width: OrbitSpacing.s),
        Expanded(flex: 10, child: _Outlined('Continue', busy ? null : onContinue)),
      ],
    );
  }
}

/// A saved entry's buttons (0.5): Delete · Copy · Bookmark, then each feature action on its own line.
class EntrySavedActions extends StatelessWidget {
  const EntrySavedActions({
    super.key,
    required this.onCopy,
    required this.onBookmark,
    required this.onDelete,
    required this.actions,
    required this.onAction,
  });

  final VoidCallback onCopy, onBookmark, onDelete;
  final List<EditorAction> actions;
  final ValueChanged<EditorAction> onAction;

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Row(
        children: [
          Expanded(child: _Outlined('Delete', onDelete, icon: Icons.delete_outline)),
          const SizedBox(width: 7),
          Expanded(child: _Outlined('Copy', onCopy, icon: Icons.content_copy_outlined)),
          const SizedBox(width: 7),
          Expanded(child: _Outlined('Bookmark', onBookmark, icon: Icons.star_border)),
        ],
      ),
      for (final a in actions) ...[const SizedBox(height: 7), _Outlined(a.label, () => onAction(a), icon: a.icon)],
    ],
  );
}
