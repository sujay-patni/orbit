import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/core/design_system/cards.dart';
import 'package:orbit/core/design_system/display/orbit_list_row.dart';
import 'package:orbit/core/design_system/layout/orbit_section.dart';
import 'package:orbit/core/theme/theme.dart';

double contrast(Color a, Color b) {
  final x = a.computeLuminance(), y = b.computeLuminance();
  return ((x > y ? x : y) + 0.05) / ((x > y ? y : x) + 0.05);
}

Future<void> pump(WidgetTester t, ThemeData theme, Widget child) async {
  t.view.physicalSize = const Size(360, 800);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  await t.pumpWidget(
    MaterialApp(
      theme: theme,
      home: Scaffold(body: ListView(children: [child])),
    ),
  );
}

void main() {
  for (final brightness in Brightness.values) {
    final dark = brightness == Brightness.dark;
    final theme = orbitTheme(brightness: brightness);
    final scheme = theme.colorScheme;

    test('P5.1 page and card surfaces (${brightness.name})', () {
      // DESIGN-OVERHAUL §2.1: one page colour; a summary card is a slightly raised fill with a hairline edge.
      expect(theme.scaffoldBackgroundColor, scheme.surface);
      expect(OrbitCard.fill(scheme), scheme.surfaceContainerLow);
      expect(OrbitCard.fill(scheme), isNot(theme.scaffoldBackgroundColor));
      if (dark) expect(theme.scaffoldBackgroundColor, Palette.black);
    });

    test('B3 OrbitText roles are colourless; on/dim keep the dark constants (${brightness.name})', () {
      for (final role in [
        OrbitText.screenTitle,
        OrbitText.section,
        OrbitText.row,
        OrbitText.rowSecondary,
        OrbitText.caption,
        OrbitText.micro,
        OrbitText.amount,
        OrbitText.amountLarge,
        OrbitText.displayFigure,
      ]) {
        expect(role.color, isNull);
      }
      if (dark) {
        expect(theme.colorScheme.onSurface, Palette.text);
        expect(theme.colorScheme.onSurfaceVariant, Palette.textDim);
      }
    });

    testWidgets('P5.1/P5.3 OrbitSection is flat with a label and inset hairlines (${brightness.name})', (t) async {
      await pump(
        t,
        theme,
        const OrbitSection(
          title: 'Preferences',
          children: [
            OrbitListRow(headline: 'Currency', trailing: Text('USD (\$)')),
            OrbitListRow(headline: 'Language'),
          ],
        ),
      );
      // DESIGN-OVERHAUL §2.3: no card, no border; rows sit on the page.
      expect(find.byType(OrbitCard), findsNothing);
      for (final m in t.widgetList<Material>(
        find.descendant(of: find.byType(OrbitSection), matching: find.byType(Material)),
      )) {
        expect(m.type, MaterialType.transparency);
      }
      final header = t.widget<Text>(find.text('Preferences'));
      expect(header.style?.color, scheme.onSurfaceVariant);
      expect(header.style?.fontSize, OrbitText.label.fontSize);
      final headerRect = t.getRect(find.text('Preferences'));
      final rowRect = t.getRect(find.byType(OrbitListRow).first);
      expect(headerRect.top, moreOrLessEquals(OrbitSpacing.sectionGap, epsilon: 1));
      expect(headerRect.left, moreOrLessEquals(OrbitSpacing.gutter, epsilon: 1));
      expect(rowRect.top - headerRect.bottom, moreOrLessEquals(OrbitSpacing.headerToCard, epsilon: 1));
      final divider = t.widget<Divider>(find.byType(Divider));
      expect(
        (divider.indent, divider.endIndent, divider.color),
        (
          OrbitSpacing.gutter,
          OrbitSpacing.gutter,
          scheme.outlineVariant,
        ),
      );
    });

    testWidgets('P5.3 the first block sits screenTop below the bar (${brightness.name})', (t) async {
      await pump(
        t,
        theme,
        const OrbitSection(
          first: true,
          title: 'General',
          children: [OrbitListRow(headline: 'Row')],
        ),
      );
      expect(t.getRect(find.text('General')).top, moreOrLessEquals(OrbitSpacing.screenTop, epsilon: 1));
    });

    testWidgets('B4 trailing value and switch end at the row end padding (${brightness.name})', (t) async {
      await pump(
        t,
        theme,
        Column(
          children: [
            const OrbitListRow(key: Key('value'), headline: 'Currency', trailing: Text('USD (\$)')),
            OrbitListRow(
              key: const Key('switch'),
              headline: 'Daily reminder',
              trailing: Switch(value: true, onChanged: (_) {}),
            ),
            const OrbitListRow(
              key: Key('long'),
              headline: 'Number format',
              trailing: Text('1,00,00,000.00 (Indian lakh and crore)', maxLines: 1, overflow: TextOverflow.ellipsis),
            ),
          ],
        ),
      );
      for (final (key, finder) in [
        ('value', find.text('USD (\$)')),
        ('switch', find.byType(Switch)),
      ]) {
        final row = t.getRect(find.byKey(Key(key)));
        expect(t.getRect(finder).right, moreOrLessEquals(row.right - OrbitSpacing.gutter, epsilon: 1), reason: key);
        expect(t.getRect(finder).left, greaterThan(row.center.dx), reason: key);
      }
      final long = t.getRect(find.byKey(const Key('long')));
      expect(t.getRect(find.textContaining('lakh')).right, lessThanOrEqualTo(long.right - OrbitSpacing.gutter + 1));
      expect(t.takeException(), isNull);
    });

    testWidgets('B3 Home summary cards keep readable labels (${brightness.name})', (t) async {
      await pump(
        t,
        theme,
        const SummaryCard(
          title: 'Get started · 1 of 3',
          body: Column(children: [OrbitListRow(headline: 'Add an account', chevron: true)]),
          footer: ['Hidden cards stay in Edit Home'],
        ),
      );
      final fill = t
          .widget<Material>(find.descendant(of: find.byType(SummaryCard), matching: find.byType(Material)).first)
          .color!;
      expect(fill, scheme.surfaceContainerLow);
      final title = t.widget<Text>(find.text('Get started · 1 of 3'));
      final row = t.widget<Text>(find.text('Add an account'));
      for (final c in [title.style!.color!, row.style!.color!]) {
        expect(contrast(c, fill), greaterThanOrEqualTo(4.5));
      }
      if (dark) {
        expect(fill, Palette.card);
        expect(title.style?.color, Palette.text);
      }
    });

    testWidgets('B3 Needs attention rows keep readable text (${brightness.name})', (t) async {
      await pump(
        t,
        theme,
        SummaryCard(
          title: 'Needs attention',
          body: AttentionRow(text: '2 captured messages to review', onTap: () {}),
        ),
      );
      final fill = t
          .widget<Material>(find.descendant(of: find.byType(SummaryCard), matching: find.byType(Material)).first)
          .color!;
      final text = t.widget<Text>(find.text('2 captured messages to review'));
      expect(text.style?.color, scheme.onSurface);
      expect(contrast(text.style!.color!, fill), greaterThanOrEqualTo(4.5));
    });
  }
}
