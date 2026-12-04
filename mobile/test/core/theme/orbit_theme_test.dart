import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/core/theme/theme.dart';

double contrast(Color a, Color b) {
  final x = a.computeLuminance();
  final y = b.computeLuminance();
  return (math.max(x, y) + 0.05) / (math.min(x, y) + 0.05);
}

/// WCAG 2.2 AA (F1 PLAN §15.5, D23): 4.5:1 for text, 3:1 for icons, outlines, focus and chart marks.
const _text = 4.5, _ui = 3.0;

/// Our own anti-glare bound for body text on the dark page (not WCAG): 0.6's F2F2F2 was 15.1:1.
const _maxDarkBody = 14.0;

void main() {
  for (final brightness in Brightness.values) {
    group(brightness.name, () {
      final theme = orbitTheme(brightness: brightness);
      final scheme = theme.colorScheme;
      final tokens = theme.extension<OrbitTokens>()!;
      final dark = brightness == Brightness.dark;
      final surfaces = <String, Color>{
        'page': theme.scaffoldBackgroundColor,
        'surface': scheme.surface,
        'surfaceContainerLowest': scheme.surfaceContainerLowest,
        'surfaceContainerLow': scheme.surfaceContainerLow,
        'surfaceContainer': scheme.surfaceContainer,
        'surfaceContainerHigh': scheme.surfaceContainerHigh,
        'surfaceContainerHighest': scheme.surfaceContainerHighest,
        if (dark) 'panelHeader': Palette.panelHeader,
      };

      void atLeast(String name, Color fg, Color bg, double need) =>
          expect(contrast(fg, bg), greaterThanOrEqualTo(need), reason: '$name ($fg on $bg)');

      test('text and amounts meet 4.5:1 on every surface', () {
        for (final MapEntry(key: s, value: bg) in surfaces.entries) {
          atLeast('onSurface on $s', scheme.onSurface, bg, _text);
          atLeast('onSurfaceVariant on $s', scheme.onSurfaceVariant, bg, _text);
          atLeast('income on $s', tokens.income, bg, _text);
          atLeast('expense on $s', tokens.expense, bg, _text);
          atLeast('transfer on $s', tokens.transfer, bg, _text);
          atLeast('error on $s', scheme.error, bg, _text);
        }
      });

      test('icons, outlines, focus and chart marks meet 3:1', () {
        final outline = theme.outlinedButtonTheme.style!.side!.resolve({})!.color;
        for (final MapEntry(key: s, value: bg) in surfaces.entries) {
          atLeast('warning on $s', tokens.warning, bg, _ui);
          atLeast('disabledContent on $s', tokens.disabledContent, bg, _ui);
          atLeast('primary (focus, selection) on $s', scheme.primary, bg, _ui);
        }
        // Outlined controls sit on the page, the surface and the fill, never on the pressed fill-2
        // (DESIGN-OVERHAUL §2.2 note 1).
        for (final s in ['page', 'surfaceContainerLowest', 'surfaceContainerLow', 'surfaceContainer']) {
          atLeast('outline on $s', scheme.outline, surfaces[s]!, _ui);
          atLeast('button outline on $s', outline, surfaces[s]!, _ui);
        }
        for (final (i, c) in tokens.chart.indexed) {
          for (final s in ['page', 'surface', 'surfaceContainer']) {
            atLeast('chart $i on $s', c, surfaces[s]!, _ui);
          }
        }
      });

      test('filled controls, selection and snackbars meet 4.5:1', () {
        atLeast('onPrimary on primary', scheme.onPrimary, scheme.primary, _text);
        atLeast('onError on error', scheme.onError, scheme.error, _text);
        atLeast('onPrimaryContainer on primaryContainer', scheme.onPrimaryContainer, scheme.primaryContainer, _text);
        atLeast('onInverseSurface on inverseSurface', scheme.onInverseSurface, scheme.inverseSurface, _text);
        atLeast(
          'inversePrimary (snackbar action) on inverseSurface',
          scheme.inversePrimary,
          scheme.inverseSurface,
          _text,
        );
        atLeast('primary on primaryContainer (selected chip)', scheme.primary, scheme.primaryContainer, _text);
        atLeast('onSurface on primaryContainer', scheme.onSurface, scheme.primaryContainer, _text);
        atLeast('income on its pill', tokens.income, tokens.incomeContainer, _text);
        atLeast('expense on its pill', tokens.expense, tokens.expenseContainer, _text);
      });

      test('Orbit Ink: indigo accent, green and red only for money (DO-1 (a))', () {
        expect(scheme.primary, dark ? const Color(0xFFA4AEFF) : const Color(0xFF3F51C7));
        expect(scheme.primary, isNot(tokens.income));
        expect(tokens.chart.first, scheme.primary);
        expect(theme.scaffoldBackgroundColor, scheme.surface);
      });

      if (dark) {
        test('body text avoids glare on the dark page', () {
          expect(contrast(scheme.onSurface, theme.scaffoldBackgroundColor), lessThanOrEqualTo(_maxDarkBody));
        });
      }

      test('no pure black on pure white, and no text role below 12 sp', () {
        expect(
          scheme.onSurface == Colors.black && surfaces.values.contains(Colors.white),
          isFalse,
        );
        expect(OrbitText.caption.fontSize, greaterThanOrEqualTo(12));
        expect(OrbitText.micro.fontSize, greaterThanOrEqualTo(12));
        expect(theme.textTheme.bodyLarge!.fontSize, 14);
      });
    });
  }
}
