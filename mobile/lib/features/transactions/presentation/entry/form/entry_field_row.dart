import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:orbit/core/design_system/design_system.dart';
import 'package:orbit/core/theme/theme.dart' show OrbitText;

/// One labelled field of the entry form, in the 0.5 style (F3 PLAN §14).
///
/// - Rows sit 48 dp apart and the whole row is a 48 dp target; the 1 dp underline is drawn over its bottom edge
///   (D-F3-12).
/// - The label column is 61 dp at font scale 1.0, grows with the scale up to 1.6× and never wraps; labels are
///   12 sp in the secondary colour and values 14 sp, as in 0.5. Every value starts at the same x.
/// - The underline starts at the value column; the active row's is the entry type's colour.
/// - [trailing] is a fixed slot at the right edge (Fees, ×, ⇅, Repeat); the value yields width to it.
/// - [supporting] and [error] are 12 sp lines under the value (D-F3-11: messages sit under their field).
class EntryFieldRow extends StatelessWidget {
  const EntryFieldRow({
    super.key,
    required this.label,
    required this.value,
    this.trailing,
    this.supporting,
    this.error,
    this.active = false,
    this.accent,
    this.onTap,
    this.semanticValue,
  });

  final String label;
  final Widget value;
  final Widget? trailing;
  final Widget? supporting;
  final String? error;
  final bool active;

  /// The active underline; the theme's primary colour when null.
  final Color? accent;
  final VoidCallback? onTap;

  /// When set, TalkBack reads the label and this value as one button instead of the value's own semantics.
  final String? semanticValue;

  static const labelWidth = 61.0;
  static const _maxScale = 1.6;
  static const _sidePadding = 2.0;
  static const _labelGap = 10.0;
  static const _maxTrailingShare = 0.4;

  /// The row's height, underline included: a 48 dp pitch.
  static const height = OrbitDimensions.touchTarget;

  /// The width of the label column at the current text scale.
  static double labelColumn(BuildContext context) =>
      labelWidth * math.min(MediaQuery.textScalerOf(context).scale(1), _maxScale);

  /// The x of the value column inside the row.
  static double valueStart(BuildContext context) => _sidePadding + labelColumn(context) + _labelGap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final start = valueStart(context);
    Widget main = ConstrainedBox(
      constraints: const BoxConstraints(minHeight: height),
      child: Padding(
        padding: const EdgeInsetsDirectional.only(start: _sidePadding),
        child: Row(
          children: [
            SizedBox(
              width: labelColumn(context),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: AlignmentDirectional.centerStart,
                child: Text(
                  label,
                  maxLines: 1,
                  softWrap: false,
                  style: OrbitText.caption.copyWith(color: error != null ? scheme.error : scheme.onSurfaceVariant),
                ),
              ),
            ),
            const SizedBox(width: _labelGap),
            Expanded(
              child: Align(
                alignment: AlignmentDirectional.centerStart,
                child: DefaultTextStyle.merge(
                  style: OrbitText.row.copyWith(color: scheme.onSurface),
                  child: value,
                ),
              ),
            ),
          ],
        ),
      ),
    );
    if (semanticValue != null) {
      main = Semantics(button: onTap != null, label: label, value: semanticValue, excludeSemantics: true, child: main);
    }
    if (onTap != null) main = InkWell(onTap: onTap, child: main);
    final lineStyle = OrbitText.caption.copyWith(color: scheme.onSurfaceVariant);
    return Stack(
      children: [
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            ConstrainedBox(
              constraints: const BoxConstraints(minHeight: height),
              child: LayoutBuilder(
                builder: (context, constraints) => Row(
                  children: [
                    Expanded(child: main),
                    if (trailing != null)
                      // A fixed slot at the right edge; at very large text it scales down instead of crowding the label.
                      ConstrainedBox(
                        constraints: BoxConstraints(maxWidth: constraints.maxWidth * _maxTrailingShare),
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: AlignmentDirectional.centerEnd,
                          child: trailing,
                        ),
                      ),
                  ],
                ),
              ),
            ),
            if (supporting != null)
              Padding(
                padding: EdgeInsetsDirectional.only(start: start, bottom: OrbitSpacing.xs),
                child: DefaultTextStyle.merge(style: lineStyle, child: supporting!),
              ),
            if (error != null)
              Padding(
                padding: EdgeInsetsDirectional.only(start: start, bottom: OrbitSpacing.xs),
                child: Semantics(
                  liveRegion: true,
                  child: Text(error!, style: OrbitText.caption.copyWith(color: scheme.error)),
                ),
              ),
          ],
        ),
        PositionedDirectional(
          start: 0,
          end: 0,
          bottom: 0,
          child: EntryUnderline(active: active, accent: accent, error: error != null),
        ),
      ],
    );
  }
}

/// The 1 dp line under a value, starting at the value column (F9 L4: the label column has none).
class EntryUnderline extends StatelessWidget {
  const EntryUnderline({super.key, this.active = false, this.accent, this.error = false});

  final bool active, error;
  final Color? accent;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: EdgeInsetsDirectional.only(start: EntryFieldRow.valueStart(context)),
      child: Divider(
        height: 1,
        thickness: 1,
        color: active ? (accent ?? scheme.primary) : (error ? scheme.error : scheme.outlineVariant),
      ),
    );
  }
}
