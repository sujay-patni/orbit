import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:orbit/core/design_system/amount_text.dart';
import 'package:orbit/core/design_system/page_frame.dart';
import 'package:orbit/core/theme/theme.dart';

/// A section title over a list or form part, with an optional text action on the right.
class SectionHeader extends StatelessWidget {
  const SectionHeader(this.title, {super.key, this.actionLabel, this.onAction});
  final String title;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) => Semantics(
    header: true,
    child: Padding(
      padding: const EdgeInsets.fromLTRB(
        OrbitSpacing.l,
        OrbitSpacing.m,
        OrbitSpacing.xs,
        OrbitSpacing.xs,
      ),
      child: Row(
        children: [
          Expanded(
            child: Text(
              title,
              style: OrbitText.dim(context, OrbitText.rowSecondary).copyWith(
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          if (actionLabel != null && onAction != null)
            TextButton(
              onPressed: onAction,
              style: TextButton.styleFrom(
                foregroundColor: Theme.of(context).colorScheme.primary,
                minimumSize: const Size(48, OrbitDimensions.touchTarget),
              ),
              child: Text(actionLabel!),
            ),
        ],
      ),
    ),
  );
}

/// A titled group of form fields or rows separated by hairlines; no box around it.
class FormSection extends StatelessWidget {
  const FormSection({super.key, this.title, required this.children});
  final String? title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      if (title != null) SectionHeader(title!),
      for (var i = 0; i < children.length; i++) ...[
        if (i > 0)
          Divider(
            height: 1,
            thickness: 1,
            indent: OrbitSpacing.l,
            color: Theme.of(context).colorScheme.outlineVariant,
          ),
        children[i],
      ],
    ],
  );
}

/// A light card with a header line (title, optional trailing widget) and a body. Used by review
/// sections; the body may be a compact Loading / Error / Empty state.
class SectionCard extends StatelessWidget {
  const SectionCard({
    super.key,
    required this.title,
    this.trailing,
    required this.child,
    this.onTap,
  });
  final String title;
  final Widget? trailing;
  final Widget child;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(
      horizontal: OrbitSpacing.l,
      vertical: OrbitSpacing.xs,
    ),
    child: Material(
      color: Theme.of(context).colorScheme.surfaceContainerLow,
      borderRadius: BorderRadius.circular(OrbitRadius.small),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Semantics(
              header: true,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(
                  OrbitSpacing.l,
                  OrbitSpacing.m,
                  OrbitSpacing.l,
                  OrbitSpacing.xs,
                ),
                child: Row(
                  children: [
                    Expanded(child: Text(title, style: OrbitText.on(context, OrbitText.section))),
                    ?trailing,
                  ],
                ),
              ),
            ),
            child,
          ],
        ),
      ),
    ),
  );
}

/// Two columns: label on the left, amount on the right, optional note under the label.
class LabelAmountRow extends StatelessWidget {
  const LabelAmountRow({
    super.key,
    required this.label,
    required this.amount,
    this.note,
    this.tone = OrbitTone.neutral,
    this.onTap,
  });
  final String label, amount;
  final String? note;
  final OrbitTone tone;
  final VoidCallback? onTap;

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
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(label, style: OrbitText.on(context, OrbitText.row)),
                  if (note != null) Text(note!, style: OrbitText.dim(context, OrbitText.caption)),
                ],
              ),
            ),
            const SizedBox(width: OrbitSpacing.m),
            Flexible(child: AmountText(amount, tone: tone)),
          ],
        ),
      ),
    ),
  );
}

/// A line of text to copy (a command, a code), with a copy button.
class CopyRow extends StatelessWidget {
  const CopyRow({
    super.key,
    required this.text,
    this.label,
    this.copiedMessage = 'Copied',
  });
  final String text;
  final String? label;
  final String copiedMessage;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(left: OrbitSpacing.l),
    child: Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (label != null) Text(label!, style: OrbitText.dim(context, OrbitText.caption)),
              SelectableText(
                text,
                style: OrbitText.on(context, OrbitText.row).copyWith(fontFamily: 'monospace'),
              ),
            ],
          ),
        ),
        IconButton(
          tooltip: 'Copy',
          icon: Icon(
            Icons.copy_outlined,
            size: 18,
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          ),
          onPressed: () async {
            await Clipboard.setData(ClipboardData(text: text));
            if (context.mounted) OrbitShell.showMessage(context, copiedMessage);
          },
        ),
      ],
    ),
  );
}

/// "‹  October 2026  ›": previous / next with a label; a null callback disables that side.
class MonthSwitcher extends StatelessWidget {
  const MonthSwitcher({
    super.key,
    required this.label,
    this.onPrevious,
    this.onNext,
    this.unit = 'month',
  });
  final String label, unit;
  final VoidCallback? onPrevious, onNext;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      IconButton(
        tooltip: 'Previous $unit',
        onPressed: onPrevious,
        icon: const Icon(Icons.chevron_left),
      ),
      Flexible(
        child: Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: OrbitText.on(context, OrbitText.row),
        ),
      ),
      IconButton(
        tooltip: 'Next $unit',
        onPressed: onNext,
        icon: const Icon(Icons.chevron_right),
      ),
    ],
  );
}

/// "Up 12.5 % vs last month". The number is masked while amounts are hidden; [upIsGood] picks the
/// tone (spending up is bad, income up is good). A null [percent] means no comparison exists.
class ChangeText extends StatelessWidget {
  const ChangeText({
    super.key,
    required this.percent,
    this.upIsGood = false,
    this.against = 'last month',
  });
  final double? percent;
  final bool upIsGood;
  final String against;

  @override
  Widget build(BuildContext context) {
    final p = percent;
    if (p == null) {
      return Text('No $against to compare', style: OrbitText.dim(context, OrbitText.caption));
    }
    final privacy = AmountPrivacy.of(context);
    if (p == 0) return Text('Same as $against', style: OrbitText.dim(context, OrbitText.caption));
    final up = p > 0;
    final tone = (up == upIsGood) ? OrbitTone.positive : OrbitTone.negative;
    final number = privacy.show(
      '${p.abs().toStringAsFixed(p.abs() < 10 ? 1 : 0)} %',
    );
    return Text(
      '${up ? 'Up' : 'Down'} $number vs $against',
      style: OrbitText.caption.copyWith(color: tone.colorOf(context)),
    );
  }
}
