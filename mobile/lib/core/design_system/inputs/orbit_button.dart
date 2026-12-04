import 'package:flutter/material.dart';
import 'package:orbit/core/theme/theme.dart';

enum OrbitButtonKind { primary, secondary, destructive }

/// Screen and sheet actions. Use one [OrbitButton.primary] per screen.
///
/// Secondary actions are outlined. Destructive actions are outlined in the error colour and are never
/// the filled accent, so they are never the most prominent action (DESIGN-STANDARDS §2).
class OrbitButton extends StatelessWidget {
  const OrbitButton.primary({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
    this.wrapLabel = false,
  }) : kind = OrbitButtonKind.primary;

  const OrbitButton.secondary({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
    this.wrapLabel = false,
  }) : kind = OrbitButtonKind.secondary;

  const OrbitButton.destructive({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
    this.wrapLabel = false,
  }) : kind = OrbitButtonKind.destructive;

  final OrbitButtonKind kind;

  /// Sentence case, starting with a verb: "Add account", not "OK".
  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;

  /// Let long tool or screen actions use more than one line at large text sizes.
  final bool wrapLabel;

  /// 40 dp visible (F1 §15 D20); [MaterialTapTargetSize.padded] keeps the hit area 48 dp.
  static const _minimumSize = Size(64, OrbitDimensions.buttonHeight);

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = wrapLabel
        ? Text(label, textAlign: TextAlign.center)
        : Text(label, maxLines: 1, overflow: TextOverflow.ellipsis);
    final iconWidget = icon == null ? null : Icon(icon);
    switch (kind) {
      case OrbitButtonKind.primary:
        final style = FilledButton.styleFrom(
          minimumSize: _minimumSize,
          tapTargetSize: MaterialTapTargetSize.padded,
        );
        return iconWidget == null
            ? FilledButton(onPressed: onPressed, style: style, child: text)
            : FilledButton.icon(onPressed: onPressed, style: style, icon: iconWidget, label: text);
      case OrbitButtonKind.secondary:
      case OrbitButtonKind.destructive:
        final destructive = kind == OrbitButtonKind.destructive;
        final style = OutlinedButton.styleFrom(
          minimumSize: _minimumSize,
          tapTargetSize: MaterialTapTargetSize.padded,
          foregroundColor: destructive ? scheme.error : null,
          side: destructive && onPressed != null ? BorderSide(color: scheme.error) : null,
        );
        return iconWidget == null
            ? OutlinedButton(onPressed: onPressed, style: style, child: text)
            : OutlinedButton.icon(onPressed: onPressed, style: style, icon: iconWidget, label: text);
    }
  }
}
