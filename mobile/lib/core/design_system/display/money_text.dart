import 'package:flutter/material.dart';
import 'package:orbit/core/design_system/format/orbit_number_format.dart';
import 'package:orbit/core/design_system/page_frame.dart';
import 'package:orbit/core/theme/theme.dart';

enum MoneyTextSize { row, large, display }

enum MoneyTextTone { neutral, income, expense, transfer, warning }

/// A one-line amount. Long values shrink to 80% and then keep their trailing digits.
class MoneyText extends StatelessWidget {
  const MoneyText(
    this.minor, {
    super.key,
    required this.currency,
    required this.format,
    this.currencySymbol,
    this.size = MoneyTextSize.row,
    this.tone = MoneyTextTone.neutral,
    this.alignment = AlignmentDirectional.centerEnd,
  });

  final int minor;
  final String currency;
  final String? currencySymbol;
  final OrbitNumberFormat format;
  final MoneyTextSize size;
  final MoneyTextTone tone;
  final AlignmentGeometry alignment;

  static const _minimumScale = 0.8;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tokens = OrbitTokens.of(context);
    final color = switch (tone) {
      MoneyTextTone.neutral => theme.colorScheme.onSurface,
      MoneyTextTone.income => tokens.income,
      MoneyTextTone.expense => tokens.expense,
      MoneyTextTone.transfer => tokens.transfer,
      MoneyTextTone.warning => tokens.warning,
    };
    final style = switch (size) {
      MoneyTextSize.row => OrbitText.on(context, OrbitText.amount),
      MoneyTextSize.large => OrbitText.on(context, OrbitText.amountLarge),
      MoneyTextSize.display => OrbitText.on(
        context,
        OrbitText.displayFigure,
      ).copyWith(fontFeatures: OrbitText.on(context, OrbitText.amount).fontFeatures),
    }.copyWith(color: color);
    final privacy = context.dependOnInheritedWidgetOfExactType<AmountPrivacy>();
    if (privacy?.hidden ?? false) {
      return Semantics(
        label: 'Hidden amount',
        excludeSemantics: true,
        child: Align(
          alignment: alignment,
          child: Text(AmountPrivacy.placeholder, style: style),
        ),
      );
    }

    final value = format.formatMinor(minor);
    final sign = minor < 0 ? value.substring(0, 1) : '';
    final digits = value.substring(sign.length);
    final symbol = currencySymbol ?? '$currency ';
    final display = '$sign$symbol$digits';
    final textScaler = MediaQuery.textScalerOf(context);

    return Semantics(
      label: '$currency $value',
      excludeSemantics: true,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final painter = TextPainter(
            textDirection: TextDirection.ltr,
            textScaler: textScaler,
            maxLines: 1,
          );
          try {
            double widthOf(String text, TextStyle measurementStyle) {
              painter.text = TextSpan(text: text, style: measurementStyle);
              painter.layout();
              return painter.width;
            }

            final available = constraints.maxWidth;
            final originalWidth = widthOf(display, style);
            var fitStyle = style;
            var visible = display;
            if (originalWidth > available) {
              final scale = (available / originalWidth).clamp(_minimumScale, 1.0);
              fitStyle = OrbitText.scaled(style, scale);
              if (widthOf(display, fitStyle) > available) {
                fitStyle = OrbitText.scaled(style, _minimumScale);
                visible = '$sign…';
                for (var i = 0; i < digits.length; i++) {
                  final candidate = '$sign…${digits.substring(i)}';
                  if (widthOf(candidate, fitStyle) <= available) {
                    visible = candidate;
                    break;
                  }
                }
              }
            }
            return Align(
              alignment: alignment,
              child: Text(
                visible,
                style: fitStyle,
                textDirection: TextDirection.ltr,
                maxLines: 1,
                softWrap: false,
                overflow: TextOverflow.clip,
              ),
            );
          } finally {
            painter.dispose();
          }
        },
      ),
    );
  }
}
