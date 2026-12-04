import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/core/design_system/display/orbit_list_row.dart';
import 'package:orbit/core/design_system/display/transaction_row.dart';
import 'package:orbit/core/design_system/inputs/orbit_button.dart';
import 'package:orbit/core/design_system/layout/orbit_scaffold.dart';
import 'package:orbit/core/theme/theme.dart';

import '../../support/design_host.dart';
import '../../support/orbit_guidelines.dart';

/// F1 PLAN §15 D20: compact visible sizes close to 0.5, 14 sp body, 48 dp hit areas, and growth (not
/// clipping) with the user's font scale.
void main() {
  Widget sample() => OrbitScaffold(
    title: 'Settings',
    actions: [OrbitHeaderAction(icon: Icons.search, label: 'Search', onPressed: () {})],
    body: ListView(
      children: [
        OrbitListRow(key: const ValueKey('one'), headline: 'Currency', onTap: () {}),
        OrbitListRow(key: const ValueKey('two'), headline: 'Backup', supporting: 'Last copy today', onTap: () {}),
        OrbitListRow(
          key: const ValueKey('three'),
          headline: 'Reminders',
          supporting: 'Daily at 9 pm, and a weekly summary on Sunday evening',
          supportingLines: 2,
          onTap: () {},
        ),
        TransactionRow(
          key: const ValueKey('tx'),
          title: 'Food › Groceries',
          subtitle: 'Card · 09:12',
          minor: -12345,
          currency: 'EUR',
          onTap: () {},
        ),
        Padding(
          padding: const EdgeInsets.all(OrbitSpacing.l),
          child: Wrap(
            spacing: OrbitSpacing.s,
            children: [
              OrbitButton.primary(key: const ValueKey('primary'), label: 'Save', onPressed: () {}),
              OrbitButton.secondary(key: const ValueKey('secondary'), label: 'Cancel', onPressed: () {}),
            ],
          ),
        ),
      ],
    ),
  );

  Future<void> pump(WidgetTester tester, double scale, Brightness brightness) async {
    tester.view.physicalSize = const Size(360, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(designHost(sample(), textScale: scale, brightness: brightness));
    await tester.pumpAndSettle();
  }

  double height(WidgetTester tester, String key) => tester.getSize(find.byKey(ValueKey(key))).height;

  testWidgets('at 100% text the visible sizes are the compact tokens', (tester) async {
    await pump(tester, 1, Brightness.dark);
    expect(height(tester, 'one'), OrbitDimensions.listRow);
    expect(height(tester, 'two'), OrbitDimensions.listRowSupporting);
    expect(height(tester, 'three'), OrbitDimensions.listRowMultiline);
    expect(height(tester, 'tx'), OrbitDimensions.listRowSupporting);
    expect(tester.getSize(find.byType(OrbitHeader)).height, greaterThanOrEqualTo(OrbitDimensions.headerHeight));
    expect(tester.getSize(find.byType(OrbitHeader)).height, lessThan(64));
    // Visible 40 dp, padded hit box 48 dp.
    for (final key in ['primary', 'secondary']) {
      expect(height(tester, key), OrbitDimensions.touchTarget);
      final visible = find.descendant(of: find.byKey(ValueKey(key)), matching: find.byType(Material)).first;
      expect(tester.getSize(visible).height, OrbitDimensions.buttonHeight);
    }
    final title = tester.widget<Text>(find.text('Currency'));
    expect(title.style!.fontSize, 14);
    expect(tester.widget<Text>(find.text('Last copy today')).style!.fontSize, 12);
  });

  for (final scale in [1.3, 2.0]) {
    for (final brightness in Brightness.values) {
      testWidgets('at ${(scale * 100).round()}% text rows grow and targets stay 48 dp (${brightness.name})', (
        tester,
      ) async {
        await pump(tester, scale, brightness);
        expect(tester.takeException(), isNull);
        expect(height(tester, 'one'), greaterThanOrEqualTo(OrbitDimensions.touchTarget));
        expect(height(tester, 'two'), greaterThan(OrbitDimensions.listRowSupporting - 1));
        // Text is scaled by the system setting, not clamped by Orbit.
        final rendered = tester.renderObject<RenderParagraph>(find.text('Currency'));
        expect(rendered.textScaler.scale(14), closeTo(14 * scale, 0.01));
        await expectMeetsOrbitGuidelines(tester);
      });
    }
  }
}
