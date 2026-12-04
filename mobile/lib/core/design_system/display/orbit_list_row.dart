import 'package:flutter/material.dart';
import 'package:orbit/core/theme/theme.dart';

/// One action in a row's trailing overflow menu.
class OrbitRowAction {
  const OrbitRowAction({required this.label, required this.onSelected, this.destructive = false});

  final String label;
  final VoidCallback onSelected;
  final bool destructive;
}

/// A list row: leading icon or avatar, headline, optional supporting text, trailing value.
///
/// Visible heights are 48 / 60 / 76 dp for one, two and three lines (F1 §15 D20, close to 0.5); larger text
/// grows the row. A tappable row is never shorter than the 48 dp touch target.
/// Use [trailing] for a value (often a `MoneyText`), [chevron] when the row opens a page, and [actions]
/// for an overflow menu instead of inline "Edit · Archive" links.
class OrbitListRow extends StatelessWidget {
  const OrbitListRow({
    super.key,
    required this.headline,
    this.headlineSpan,
    this.supporting,
    this.supportingLines = 1,
    this.leading,
    this.trailing,
    this.chevron = false,
    this.actions = const [],
    this.onTap,
    this.selected = false,
    this.semanticLabel,
  }) : assert(supportingLines == 1 || supportingLines == 2);

  final String headline;

  /// Optional visual formatting with [headline] retained as the plain accessibility label.
  final InlineSpan? headlineSpan;
  final String? supporting;
  final int supportingLines;
  final Widget? leading;
  final Widget? trailing;
  final bool chevron;
  final List<OrbitRowAction> actions;
  final VoidCallback? onTap;
  final bool selected;

  /// Replaces the merged headline, supporting text and trailing value for TalkBack.
  final String? semanticLabel;

  double get _minHeight => supporting == null
      ? OrbitDimensions.listRow
      : supportingLines == 1
      ? OrbitDimensions.listRowSupporting
      : OrbitDimensions.listRowMultiline;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final titleStyle = OrbitText.row.copyWith(color: selected ? scheme.primary : scheme.onSurface);
    final row = ConstrainedBox(
      constraints: BoxConstraints(minHeight: _minHeight),
      child: Padding(
        padding: EdgeInsetsDirectional.only(
          start: OrbitSpacing.gutter,
          end: actions.isEmpty ? OrbitSpacing.gutter : OrbitSpacing.xs,
          top: OrbitSpacing.s,
          bottom: OrbitSpacing.s,
        ),
        child: Row(
          children: [
            if (leading != null) ...[
              IconTheme.merge(
                data: IconThemeData(color: scheme.onSurfaceVariant, size: OrbitDimensions.rowIcon),
                child: leading!,
              ),
              const SizedBox(width: OrbitSpacing.l),
            ],
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  if (headlineSpan case final span?)
                    Text.rich(
                      span,
                      semanticsLabel: headline,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: titleStyle,
                    )
                  else
                    Text(headline, maxLines: 1, overflow: TextOverflow.ellipsis, style: titleStyle),
                  if (supporting != null)
                    Text(
                      supporting!,
                      maxLines: supportingLines,
                      overflow: TextOverflow.ellipsis,
                      style: OrbitText.rowSecondary.copyWith(color: scheme.onSurfaceVariant),
                    ),
                ],
              ),
            ),
            if (trailing != null) ...[
              const SizedBox(width: OrbitSpacing.m),
              // B4 (F9 r5): the loose slot shares free space with the Expanded headline, so align the
              // value or switch to the row's end instead of letting it start mid-row.
              Flexible(
                child: Align(alignment: AlignmentDirectional.centerEnd, child: trailing!),
              ),
            ],
            if (selected && trailing == null) ...[
              const SizedBox(width: OrbitSpacing.m),
              Icon(Icons.check, color: scheme.primary),
            ],
            if (chevron) ...[
              const SizedBox(width: OrbitSpacing.xs),
              Icon(Icons.chevron_right, color: scheme.onSurfaceVariant),
            ],
          ],
        ),
      ),
    );
    final content = Semantics(
      button: onTap != null,
      selected: selected,
      label: semanticLabel,
      excludeSemantics: semanticLabel != null,
      child: onTap == null ? row : InkWell(onTap: onTap, child: row),
    );
    if (actions.isEmpty) return MergeSemantics(child: content);
    return Row(
      children: [
        Expanded(child: MergeSemantics(child: content)),
        PopupMenuButton<OrbitRowAction>(
          tooltip: 'More options for $headline',
          icon: Icon(Icons.more_vert, color: scheme.onSurfaceVariant),
          onSelected: (action) => action.onSelected(),
          itemBuilder: (_) => [
            for (final action in actions)
              PopupMenuItem(
                value: action,
                child: Text(
                  action.label,
                  style: action.destructive ? theme.textTheme.bodyLarge?.copyWith(color: scheme.error) : null,
                ),
              ),
          ],
        ),
        const SizedBox(width: OrbitSpacing.xs),
      ],
    );
  }
}
