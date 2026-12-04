import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/core/theme/theme.dart';

/// F1 PLAN §18: component text styles that replace the ambient style keep the theme's font family, so chip
/// labels are not drawn in a fallback font (the Linux image goldens showed placeholder boxes).
void main() {
  for (final brightness in Brightness.values) {
    group(brightness.name, () {
      final theme = orbitTheme(brightness: brightness);
      final family = theme.textTheme.bodyLarge?.fontFamily;

      test('the theme names a font family', () => expect(family, isNotNull));

      test('chip and list tile styles carry the theme font family', () {
        expect(theme.chipTheme.labelStyle?.fontFamily, family);
        expect(theme.listTileTheme.titleTextStyle?.fontFamily, family);
        expect(theme.listTileTheme.subtitleTextStyle?.fontFamily, family);
      });

      test('size, weight and colour of the chip label are unchanged', () {
        final label = theme.chipTheme.labelStyle!;
        expect(label.fontSize, OrbitText.row.fontSize);
        expect(label.fontWeight, OrbitText.row.fontWeight);
        expect(label.color, theme.colorScheme.onSurface);
      });

      testWidgets('an ActionChip label renders in the theme font family', (tester) async {
        await tester.pumpWidget(
          MaterialApp(
            theme: theme,
            home: Scaffold(
              body: Center(
                child: ActionChip(label: const Text('Coffee'), onPressed: () {}),
              ),
            ),
          ),
        );
        final paragraph = tester.renderObject<RenderParagraph>(find.text('Coffee'));
        expect(paragraph.text.style?.fontFamily, family);
      });
    });
  }
}
