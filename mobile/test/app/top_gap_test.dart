// DESIGN-OVERHAUL §3.9 (step 2a): content starts right under the bar on More, Capture, Monthly review,
// Help and Stats, with Android's top inset applied once (by the bar), never again as list padding.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/core/design_system/charts.dart';
import 'package:orbit/core/design_system/components.dart';
import 'package:orbit/core/design_system/layout/orbit_scaffold.dart';
import 'package:orbit/core/theme/theme.dart';
import 'package:orbit/features/capture/presentation/capture_inbox_screen.dart';
import 'package:orbit/features/capture/presentation/capture_routes.dart';
import 'package:orbit/features/help/presentation/help_routes.dart';
import 'package:orbit/features/more/presentation/more_routes.dart';
import 'package:orbit/features/review/presentation/review_routes.dart';
import 'package:orbit/features/stats/presentation/stats_screen.dart';

import '../features/transactions/money_harness.dart';

/// Status-bar height on the owner's class of phone; the bar consumes it once.
const _inset = 24.0;

/// The gap allowed between the bar's bottom and the first content (§3.9: 8 dp, plus rounding of text boxes).
const _maxGap = OrbitSpacing.screenTop + 4;

Future<void> _settle(WidgetTester t, bool Function() ready) async {
  for (var i = 0; i < 400 && !ready(); i++) {
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
    await t.pump();
  }
  await t.pump();
}

/// Bottom of the screen's header (the last [OrbitHeader] in the tree is the visible page's).
double _barBottom(WidgetTester t) => t.getRect(find.byType(OrbitHeader).last).bottom;

/// Top of the highest Text, field or chart drawn below the header.
double _firstContentTop(WidgetTester t) {
  final bar = _barBottom(t);
  var top = double.infinity;
  for (final finder in [find.byType(Text), find.byType(TextField), find.byType(CustomPaint), find.byType(RichText)]) {
    for (final e in finder.evaluate()) {
      final box = e.renderObject;
      if (box is! RenderBox || !box.hasSize || !box.attached) continue;
      final rect = box.localToGlobal(Offset.zero) & box.size;
      if (rect.height == 0 || rect.top < bar - 0.5) continue;
      if (rect.top < top) top = rect.top;
    }
  }
  return top;
}

void main() {
  late MoneyHarness h;

  Future<void> boot(WidgetTester t, String route, Brightness brightness) async {
    t.view.padding = const FakeViewPadding(top: _inset * 3); // physical px at the harness's 3.0 ratio
    addTearDown(t.view.resetPadding);
    h = MoneyHarness();
    await h.boot(
      t,
      route,
      theme: orbitTheme(brightness: brightness),
      extraRoutes: {...moreRoutes, ...captureRoutes, ...reviewRoutes, ...helpRoutes},
    );
  }

  for (final brightness in Brightness.values) {
    final mode = brightness.name;

    testWidgets('More starts under the bar ($mode)', (t) async {
      await boot(t, 'more', brightness);
      expect(_firstContentTop(t) - _barBottom(t), lessThanOrEqualTo(_maxGap));
      await h.close(t);
    });

    testWidgets('Capture inbox list starts under the bar ($mode)', (t) async {
      await boot(t, 'txs', brightness);
      h.nav.push<void>('capture').ignore();
      await _settle(
        t,
        () => find.byType(CaptureInbox).evaluate().isNotEmpty && find.byType(EmptyNote).evaluate().isNotEmpty,
      );
      // The harness has no native bridge, so the inbox shows its Retry state. Every state shares the list
      // frame: its first child sits directly under the bar, with no inherited status-bar inset.
      final list = find.descendant(of: find.byType(CaptureInbox), matching: find.byType(Scrollable)).first;
      final firstChild = find.descendant(of: list, matching: find.byType(EmptyNote)).first;
      expect(t.getRect(firstChild).top - _barBottom(t), lessThanOrEqualTo(1));
      await h.close(t);
    });

    testWidgets('Monthly review starts under the bar ($mode)', (t) async {
      await boot(t, 'monthly-review?month=2026-11', brightness);
      await _settle(t, () => find.textContaining('Loading').evaluate().isEmpty);
      expect(_firstContentTop(t) - _barBottom(t), lessThanOrEqualTo(_maxGap));
      await h.close(t);
    });

    testWidgets('Stats list starts right under its tabs ($mode)', (t) async {
      await boot(t, 'stats', brightness);
      final list = find.byKey(const PageStorageKey('money.stats'));
      final pie = find.descendant(of: list, matching: find.byType(LabelledPie));
      final tabs = t.getRect(find.byType(OrbitTabStrip));
      expect(t.getRect(pie).top - tabs.bottom, lessThanOrEqualTo(1));
      expect(t.getSize(pie).height, statsPieHeight);
      await h.close(t);
    });
  }

  // Once, dark first (DO-6): Help's article cache is shared by every test in this file.
  testWidgets('Help starts under the bar (dark)', (t) async {
    await boot(t, 'help', Brightness.dark);
    await _settle(t, () => find.byType(TextField).evaluate().isNotEmpty);
    expect(find.byType(TextField), findsOneWidget);
    expect(_firstContentTop(t) - _barBottom(t), lessThanOrEqualTo(_maxGap));
    await h.close(t);
  });
}
