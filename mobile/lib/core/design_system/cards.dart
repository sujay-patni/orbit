import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart' show CustomSemanticsAction;
import 'package:orbit/core/design_system/amount_text.dart';
import 'package:orbit/core/design_system/components.dart' show ReorderHandle;
import 'package:orbit/core/design_system/page_frame.dart';
import 'package:orbit/core/theme/theme.dart';

/// One line of a [SummaryCard]: label, amount (masked), optional note, tone.
class SummaryLine {
  const SummaryLine({
    required this.label,
    required this.amount,
    this.note,
    this.tone = OrbitTone.neutral,
  });
  final String label, amount;
  final String? note;
  final OrbitTone tone;
}

/// A Home / review summary card (F7 gaps 1 and 2): a title, up to three [lines], an optional [footer]
/// (freshness, coverage), or a [body] in place of the lines (a compact Loading / Error / Empty state).
/// [practice] draws the outlined "Practice · not real money" variant for paper trading.
class SummaryCard extends StatelessWidget {
  const SummaryCard({
    super.key,
    required this.title,
    this.lines = const [],
    this.footer = const [],
    this.body,
    this.practice = false,
    this.onTap,
    this.trailing,
  });

  static const practiceLabel = 'Practice · not real money';

  final String title;
  final List<SummaryLine> lines;
  final List<String> footer;
  final Widget? body, trailing;
  final bool practice;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    assert(lines.length <= 3, 'A summary card shows at most three lines.');
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(OrbitRadius.small),
      side: practice ? BorderSide(color: Theme.of(context).colorScheme.outlineVariant) : BorderSide.none,
    );
    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: OrbitSpacing.l,
        vertical: OrbitSpacing.xs,
      ),
      child: Material(
        color: practice ? Colors.transparent : Theme.of(context).colorScheme.surfaceContainerLow,
        shape: shape,
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: OrbitSpacing.m),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: OrbitSpacing.l,
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Semantics(
                          header: true,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(title, style: OrbitText.on(context, OrbitText.section)),
                              if (practice) Text(practiceLabel, style: OrbitText.dim(context, OrbitText.caption)),
                            ],
                          ),
                        ),
                      ),
                      ?trailing,
                      if (onTap != null && trailing == null)
                        Icon(
                          Icons.chevron_right,
                          size: 18,
                          color: Theme.of(context).colorScheme.onSurfaceVariant,
                        ),
                    ],
                  ),
                ),
                if (body != null)
                  body!
                else
                  for (final l in lines)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(
                        OrbitSpacing.l,
                        OrbitSpacing.s,
                        OrbitSpacing.l,
                        0,
                      ),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(l.label, style: OrbitText.dim(context, OrbitText.rowSecondary)),
                                if (l.note != null)
                                  Text(
                                    AmountPrivacy.of(context).show(l.note!),
                                    style: OrbitText.dim(context, OrbitText.caption),
                                  ),
                              ],
                            ),
                          ),
                          const SizedBox(width: OrbitSpacing.m),
                          Flexible(child: AmountText(l.amount, tone: l.tone)),
                        ],
                      ),
                    ),
                if (footer.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(
                      OrbitSpacing.l,
                      OrbitSpacing.s,
                      OrbitSpacing.l,
                      0,
                    ),
                    child: Text(footer.join(' · '), style: OrbitText.dim(context, OrbitText.caption)),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// A small mark + label: near / over, short / long / unknown, new / changed, a reason.
class StatusChip extends StatelessWidget {
  const StatusChip(this.label, {super.key, this.tone = OrbitTone.dim});
  final String label;
  final OrbitTone tone;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(
      horizontal: OrbitSpacing.s,
      vertical: 1,
    ),
    decoration: BoxDecoration(
      border: Border.all(
        color: tone == OrbitTone.dim
            ? Theme.of(context).colorScheme.outlineVariant
            : tone.colorOf(context).withValues(alpha: 0.6),
      ),
      borderRadius: BorderRadius.circular(OrbitRadius.pill),
    ),
    child: Text(
      label,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: OrbitText.caption.copyWith(
        color: tone == OrbitTone.dim ? Theme.of(context).colorScheme.onSurfaceVariant : tone.colorOf(context),
      ),
    ),
  );
}

/// A "needs attention" line (F7 gap 5): severity mark, a text whose amounts the caller already masked
/// (`AmountPrivacy.show`), and a tap target.
class AttentionRow extends StatelessWidget {
  const AttentionRow({
    super.key,
    required this.text,
    this.severity = OrbitTone.warning,
    required this.onTap,
  });
  final String text;
  final OrbitTone severity;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => InkWell(
    onTap: onTap,
    child: ConstrainedBox(
      constraints: const BoxConstraints(minHeight: OrbitDimensions.touchTarget),
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: OrbitSpacing.l,
          vertical: OrbitSpacing.s,
        ),
        child: Row(
          children: [
            ExcludeSemantics(
              child: Container(
                width: 8,
                height: 8,
                decoration: BoxDecoration(
                  color: severity.colorOf(context),
                  shape: BoxShape.circle,
                ),
              ),
            ),
            const SizedBox(width: OrbitSpacing.m),
            Expanded(child: Text(text, style: OrbitText.on(context, OrbitText.row))),
            Icon(Icons.chevron_right, size: 18, color: Theme.of(context).colorScheme.onSurfaceVariant),
          ],
        ),
      ),
    ),
  );
}

/// "View all (12)" under a shortened list.
class ViewAllRow extends StatelessWidget {
  const ViewAllRow({
    super.key,
    required this.count,
    required this.onTap,
    this.label = 'View all',
  });
  final int count;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => InkWell(
    onTap: onTap,
    child: SizedBox(
      height: OrbitDimensions.touchTarget,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: OrbitSpacing.l),
        child: Align(
          alignment: AlignmentDirectional.centerStart,
          child: Text(
            '$label ($count)',
            style: OrbitText.row.copyWith(color: Theme.of(context).colorScheme.primary),
          ),
        ),
      ),
    ),
  );
}

/// Edit Home row (F7 gap 6): a switch, a title and a move handle, with Move up / Move down as
/// accessibility actions.
class ReorderRow extends StatelessWidget {
  const ReorderRow({
    super.key,
    required this.title,
    required this.shown,
    required this.onShown,
    required this.onMove,
    this.subtitle,
  });
  final String title;
  final String? subtitle;
  final bool shown;
  final ValueChanged<bool>? onShown;

  /// -1 = up, 1 = down.
  final ValueChanged<int> onMove;

  @override
  Widget build(BuildContext context) => Semantics(
    customSemanticsActions: {
      const CustomSemanticsAction(label: 'Move up'): () => onMove(-1),
      const CustomSemanticsAction(label: 'Move down'): () => onMove(1),
    },
    child: ConstrainedBox(
      constraints: const BoxConstraints(minHeight: OrbitDimensions.touchTarget),
      child: Row(
        children: [
          SizedBox(
            width: 60,
            child: Switch(value: shown, onChanged: onShown),
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: OrbitText.on(context, OrbitText.row),
                ),
                if (subtitle != null) Text(subtitle!, style: OrbitText.dim(context, OrbitText.caption)),
              ],
            ),
          ),
          ReorderHandle(onMove: onMove),
        ],
      ),
    ),
  );
}

/// A row with a leading checkbox (batch approve). Tapping anywhere toggles it.
class SelectableRow extends StatelessWidget {
  const SelectableRow({
    super.key,
    required this.selected,
    required this.onChanged,
    required this.child,
  });
  final bool selected;
  final ValueChanged<bool> onChanged;
  final Widget child;

  @override
  Widget build(BuildContext context) => Semantics(
    checked: selected,
    child: InkWell(
      onTap: () => onChanged(!selected),
      child: ConstrainedBox(
        constraints: const BoxConstraints(
          minHeight: OrbitDimensions.touchTarget,
        ),
        child: Row(
          children: [
            SizedBox(
              width: 52,
              child: Checkbox(
                value: selected,
                onChanged: (v) => onChanged(v ?? false),
              ),
            ),
            Expanded(child: child),
          ],
        ),
      ),
    ),
  );
}

/// Two actions pinned at the bottom of a screen (above the tab bar when shown): an outlined
/// [secondaryLabel] and a filled [primaryLabel]. A null callback disables that button.
class ActionBar extends StatelessWidget {
  const ActionBar({
    super.key,
    required this.primaryLabel,
    this.onPrimary,
    this.secondaryLabel,
    this.onSecondary,
  });
  final String primaryLabel;
  final String? secondaryLabel;
  final VoidCallback? onPrimary, onSecondary;

  @override
  Widget build(BuildContext context) {
    const shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.all(Radius.circular(OrbitRadius.small)),
    );
    const size = Size(64, OrbitDimensions.touchTarget);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surface,
        border: Border(top: BorderSide(color: Theme.of(context).colorScheme.outlineVariant)),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: OrbitSpacing.l,
          vertical: OrbitSpacing.s,
        ),
        child: Row(
          children: [
            if (secondaryLabel != null) ...[
              Expanded(
                child: OutlinedButton(
                  onPressed: onSecondary,
                  style: OutlinedButton.styleFrom(
                    foregroundColor: Theme.of(context).colorScheme.onSurface,
                    minimumSize: size,
                    shape: shape,
                  ),
                  child: Text(
                    secondaryLabel!,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ),
              const SizedBox(width: OrbitSpacing.m),
            ],
            Expanded(
              child: FilledButton(
                onPressed: onPrimary,
                style: FilledButton.styleFrom(minimumSize: size, shape: shape),
                child: Text(
                  primaryLabel,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// A thin progress bar. [value] is spent / target (above 1 = over, drawn full in the expense colour);
/// [reserved] adds a lighter part before it (goals: reserved + spent); [today] marks where the period
/// is (budgets: share of the month gone).
class ProgressBar extends StatelessWidget {
  const ProgressBar({
    super.key,
    required this.value,
    this.reserved,
    this.today,
    this.tone,
    this.semanticLabel,
  });
  final double value;
  final double? reserved, today;
  final OrbitTone? tone;
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) {
    final over = value > 1;
    final color = (tone ?? (over ? OrbitTone.negative : OrbitTone.positive)).colorOf(context);
    double clamp(double v) => v.clamp(0.0, 1.0);
    final r = clamp(reserved ?? 0);
    final v = clamp(value);
    return Semantics(
      label: semanticLabel,
      child: SizedBox(
        height: 10,
        child: LayoutBuilder(
          builder: (context, c) {
            final w = c.maxWidth;
            return Stack(
              clipBehavior: Clip.none,
              children: [
                Positioned(
                  left: 0,
                  right: 0,
                  top: 3,
                  height: 4,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: Theme.of(context).colorScheme.outlineVariant,
                      borderRadius: BorderRadius.circular(OrbitRadius.pill),
                    ),
                  ),
                ),
                if (r > 0)
                  Positioned(
                    left: 0,
                    top: 3,
                    height: 4,
                    width: w * clamp(r + v),
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: color.withValues(alpha: 0.35),
                        borderRadius: BorderRadius.circular(OrbitRadius.pill),
                      ),
                    ),
                  ),
                Positioned(
                  left: 0,
                  top: 3,
                  height: 4,
                  width: w * v,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: color,
                      borderRadius: BorderRadius.circular(OrbitRadius.pill),
                    ),
                  ),
                ),
                if (today != null)
                  Positioned(
                    left: (w * clamp(today!) - 1).clamp(0.0, w - 2),
                    top: 0,
                    width: 2,
                    height: 10,
                    child: ColoredBox(color: Theme.of(context).colorScheme.onSurface),
                  ),
              ],
            );
          },
        ),
      ),
    );
  }
}
