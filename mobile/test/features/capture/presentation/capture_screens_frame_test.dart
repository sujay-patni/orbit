// Device wave (14 Nov): the capture screens as routes, with NO test Scaffold around them. On the phone the
// setup screen showed "No Material widget found" because the widget tests always supplied a Scaffold.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/features/capture/data/capture_bridge.dart';
import 'package:orbit/features/capture/presentation/capture_inbox_screen.dart';
import 'package:orbit/features/capture/presentation/capture_setup_screen.dart';

import '../../transactions/money_harness.dart';

void main() {
  Future<void> settle(WidgetTester t, MoneyHarness h) async {
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
    await h.settle(t);
  }

  testWidgets('capture setup route renders its controls on its own page frame', (t) async {
    final h = MoneyHarness();
    await h.boot(t, 'preview', preview: const CaptureSetupScreen(bridge: NoCaptureBridge()));
    await settle(t, h);
    expect(t.takeException(), isNull);
    expect(find.byType(Scaffold), findsWidgets);
    expect(find.widgetWithText(SwitchListTile, 'Automatic capture'), findsOneWidget);
    expect(find.text('Notification access'), findsOneWidget);
    await h.close(t);
  });

  testWidgets('capture inbox route renders on its own page frame', (t) async {
    final h = MoneyHarness();
    // Boot on another page, then open the inbox: its loading spinner never lets the harness's pumpAndSettle finish.
    await h.boot(
      t,
      'edit/new',
      previous: 'txs',
      preview: const CaptureInboxScreen(bridge: NoCaptureBridge()),
    );
    unawaited(h.nav.push('preview'));
    for (var i = 0; i < 100; i++) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
      await t.pump();
      final loaded = find.byType(CaptureInbox).evaluate().isNotEmpty;
      if (loaded && find.byType(CircularProgressIndicator).evaluate().isEmpty) break;
    }
    expect(t.takeException(), isNull);
    expect(find.textContaining('Automatic capture is not set up yet'), findsOneWidget);
    expect(find.widgetWithText(TextButton, 'Set up'), findsOneWidget);
    await h.close(t);
  });
}
