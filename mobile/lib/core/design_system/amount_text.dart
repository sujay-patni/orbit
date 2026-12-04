import 'package:flutter/material.dart';

import 'package:orbit/core/design_system/page_frame.dart';
import 'package:orbit/core/theme/theme.dart';
import 'package:orbit/shared/ledger/domain/money.dart';

/// Tone of a value or mark: plain, good (income colour), bad (expense colour), warning, dim.
enum OrbitTone {
  neutral,
  positive,
  negative,
  warning,
  dim;

  /// This tone's colour in the active theme (F1 §15 D22: dark-only constants were unreadable in light).
  Color colorOf(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final tokens = OrbitTokens.of(context);
    return switch (this) {
      OrbitTone.neutral => scheme.onSurface,
      OrbitTone.positive => tokens.income,
      OrbitTone.negative => tokens.expense,
      OrbitTone.warning => tokens.warning,
      OrbitTone.dim => scheme.onSurfaceVariant,
    };
  }

  /// Good when above zero, bad when below, plain at zero.
  static OrbitTone bySign(num v) => v > 0 ? positive : (v < 0 ? negative : neutral);
}

/// An amount or a percentage (F9 A): equal-width digits, masked while amounts are hidden, one line
/// that shrinks rather than wraps. Counts ("3 entries") are never masked and do not use this.
class AmountText extends StatelessWidget {
  const AmountText(
    this.text, {
    super.key,
    this.tone = OrbitTone.neutral,
    this.large = false,
    this.textAlign = TextAlign.end,
    this.style,
  });

  /// A formatted money amount (`money(minor, code)`).
  AmountText.money(
    int minor,
    String currency, {
    Key? key,
    OrbitTone? tone,
    bool large = false,
    TextAlign textAlign = TextAlign.end,
    TextStyle? style,
  }) : this(
         money(minor, currency),
         key: key,
         tone: tone ?? OrbitTone.neutral,
         large: large,
         textAlign: textAlign,
         style: style,
       );

  /// A percentage such as "12.5 %": masked like an amount, because it reveals proportions.
  AmountText.percent(
    num value, {
    Key? key,
    int digits = 1,
    OrbitTone tone = OrbitTone.neutral,
    bool large = false,
    TextAlign textAlign = TextAlign.end,
  }) : this(
         '${value.toStringAsFixed(digits)} %',
         key: key,
         tone: tone,
         large: large,
         textAlign: textAlign,
       );

  final String text;
  final OrbitTone tone;
  final bool large;
  final TextAlign textAlign;

  /// Overrides on top of [OrbitText.on(context, OrbitText.amount)] / [OrbitText.on(context, OrbitText.amountLarge)].
  final TextStyle? style;

  @override
  Widget build(BuildContext context) {
    final base = (large ? OrbitText.on(context, OrbitText.amountLarge) : OrbitText.on(context, OrbitText.amount))
        .copyWith(color: tone.colorOf(context))
        .merge(style);
    final shown = AmountPrivacy.of(context).show(text);
    return Semantics(
      label: shown == AmountPrivacy.placeholder ? 'Hidden amount' : null,
      child: ExcludeSemantics(
        excluding: shown == AmountPrivacy.placeholder,
        child: FittedBox(
          fit: BoxFit.scaleDown,
          alignment: switch (textAlign) {
            TextAlign.start || TextAlign.left => AlignmentDirectional.centerStart,
            TextAlign.center => AlignmentDirectional.center,
            _ => AlignmentDirectional.centerEnd,
          },
          child: Text(
            shown,
            maxLines: 1,
            softWrap: false,
            textAlign: textAlign,
            style: base,
          ),
        ),
      ),
    );
  }
}
