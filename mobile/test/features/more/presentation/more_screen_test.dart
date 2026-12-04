import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/app/route_table.dart';
import 'package:orbit/core/design_system/layout/orbit_scaffold.dart';
import 'package:orbit/core/design_system/layout/orbit_section.dart';
import 'package:orbit/core/design_system/page_frame.dart';
import 'package:orbit/core/routing/navigation.dart';
import 'package:orbit/core/theme/theme.dart';
import 'package:orbit/features/backup/data/auto_backup.dart';
import 'package:orbit/features/capture/capture.dart' show CaptureReads;
import 'package:orbit/features/more/presentation/more_routes.dart';
import 'package:orbit/features/more/presentation/more_screen.dart';

import '../../../support/orbit_guidelines.dart';

/// Synthetic Capture counts; only the two members the More row reads are implemented.
class _FakeReads implements CaptureReads {
  _FakeReads(this.counts);
  ({int open, int unread})? counts;
  final changes = StreamController<void>.broadcast();

  @override
  Stream<void> get attentionChanges => changes.stream;

  @override
  Future<({int open, int unread})?> attentionCounts() async => counts;

  Future<void> close() => changes.close();

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

double _contrast(Color a, Color b) {
  final x = a.computeLuminance(), y = b.computeLuminance();
  return ((x > y ? x : y) + 0.05) / ((x > y ? y : x) + 0.05);
}

void main() {
  late OrbitNavigator nav;
  late ValueNotifier<AutoBackupStatus> backup;
  var hidden = false;

  Widget host({ThemeData? theme, CaptureReads? reads}) {
    nav = OrbitNavigator((context, settings) {
      if (settings.name == 'more' && reads != null) return MoreScreen(captureReads: reads);
      final match =
          ![
            'more',
            'style',
            'feedback',
          ].contains(settings.name)
          ? null
          : RouteTable.matchIn(moreRoutes, settings);
      return match == null ? Scaffold(body: Text('Destination: ${settings.name}')) : match.$1(context, match.$2);
    });
    backup = ValueNotifier(const AutoBackupStatus());
    return MaterialApp(
      theme: theme ?? orbitTheme(),
      builder: (context, child) => AmountPrivacy(
        hidden: hidden,
        enabled: true,
        toggle: () {},
        child: OrbitShell(
          nav: nav,
          backupStatus: backup,
          openBackup: () {},
          hideBackupBanner: () {},
          leaveApp: () {},
          child: child!,
        ),
      ),
      home: Navigator(
        key: nav.key,
        observers: [nav.observer],
        initialRoute: 'more',
        onGenerateRoute: (settings) => nav.route(settings),
      ),
    );
  }

  tearDown(() {
    nav.dispose();
    backup.dispose();
  });

  testWidgets('More groups tools and app settings above the version', (t) async {
    t.view.physicalSize = const Size(360, 780);
    t.view.devicePixelRatio = 1;
    t.platformDispatcher.textScaleFactorTestValue = 1.3;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
    await t.pumpWidget(host());
    expect(find.text('More'), findsWidgets);
    expect(find.text('Tools'), findsOneWidget);
    expect(find.text('App'), findsOneWidget);
    expect(t.getTopLeft(find.text('Tools')).dy, lessThan(t.getTopLeft(find.text('App')).dy));
    expect(find.text('Style'), findsNothing);
    final semantics = t.ensureSemantics();
    try {
      await expectMeetsOrbitGuidelines(t);
    } finally {
      semantics.dispose();
    }
    await t.scrollUntilVisible(find.text('Orbit 0.6.0'), 250);
    expect(find.text('Orbit 0.6.0'), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  testWidgets('every More tile opens its route and Back returns to More', (
    t,
  ) async {
    await t.pumpWidget(host());
    for (final tile in MoreScreen.tiles) {
      final label = find.text(tile.$1);
      await t.scrollUntilVisible(label, 160);
      await t.ensureVisible(label);
      await t.pumpAndSettle();
      await t.tap(label);
      await t.pumpAndSettle();
      expect(nav.current, tile.$3);
      nav.key.currentState!.pop();
      await t.pumpAndSettle();
      expect(nav.current, 'more');
    }
  });

  // 'help' is F8's Help centre now (test/features/help).
  for (final route in ['style', 'feedback']) {
    testWidgets(
      '$route shows selectable help text, tabs and Back while amounts hidden',
      (t) async {
        hidden = true;
        await t.pumpWidget(host());
        unawaited(nav.push<void>(route));
        await t.pumpAndSettle();
        final (title, body) = MoreInfoScreen.content(route);
        expect(find.widgetWithText(SelectableText, body), findsOneWidget);
        expect(find.widgetWithText(OrbitTopBar, title), findsOneWidget);
        expect(find.text('Money'), findsOneWidget);
        expect(find.byTooltip('Hide amounts'), findsNothing);
        await t.tap(find.byTooltip('Back'));
        await t.pumpAndSettle();
        expect(nav.current, 'more');
        expect(find.byTooltip('Show amounts'), findsOneWidget);
        expect(t.takeException(), isNull);
      },
    );
  }

  for (final brightness in Brightness.values) {
    testWidgets('More rows are flat, 56 dp, chevron-free and start under the bar (${brightness.name})', (t) async {
      t.view.physicalSize = const Size(360, 780);
      t.view.devicePixelRatio = 1;
      t.view.padding = const FakeViewPadding(top: 24);
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      addTearDown(t.view.resetPadding);
      final theme = orbitTheme(brightness: brightness);
      final scheme = theme.colorScheme;
      await t.pumpWidget(host(theme: theme));
      await t.pumpAndSettle();
      expect(find.byIcon(Icons.chevron_right), findsNothing);
      expect(find.byType(OrbitCard), findsNothing);
      final bar = t.getRect(find.byType(OrbitHeader));
      final label = t.getRect(find.text('Tools'));
      // §3.9: the first group's label sits 8 dp under the bar, with no list padding or status-bar inset.
      expect(label.top - bar.bottom, lessThanOrEqualTo(OrbitSpacing.screenTop + 4));
      final firstRow = t.getRect(find.byKey(const ValueKey('more.goals')));
      expect(
        firstRow.top - bar.bottom,
        lessThanOrEqualTo(OrbitSpacing.screenTop + label.height + OrbitSpacing.headerToCard + 1),
      );
      for (final tile in MoreScreen.tiles.take(4)) {
        final row = find.byKey(ValueKey('more.${tile.$3}'));
        expect(t.getSize(row).height, greaterThanOrEqualTo(MoreScreen.rowHeight));
        final icon = t.widget<Icon>(find.descendant(of: row, matching: find.byType(Icon)));
        expect(icon.size, 24);
        final iconColor = IconTheme.of(t.element(find.descendant(of: row, matching: find.byType(Icon)))).color!;
        expect(iconColor, scheme.onSurfaceVariant);
        expect(_contrast(iconColor, scheme.surface), greaterThanOrEqualTo(3));
        final text = t.widget<Text>(find.descendant(of: row, matching: find.text(tile.$1)));
        expect(text.style?.fontSize, 14);
        expect(_contrast(text.style!.color!, scheme.surface), greaterThanOrEqualTo(4.5));
      }
      final groupLabel = t.widget<Text>(find.text('Tools'));
      expect(_contrast(groupLabel.style!.color!, scheme.surface), greaterThanOrEqualTo(4.5));
      expect(t.takeException(), isNull);
    });

    testWidgets('Capture row shows the open count from Capture reads (${brightness.name})', (t) async {
      final theme = orbitTheme(brightness: brightness);
      final scheme = theme.colorScheme;
      final reads = _FakeReads((open: 3, unread: 1));
      addTearDown(reads.close);
      await t.pumpWidget(host(theme: theme, reads: reads));
      await t.pumpAndSettle();
      final status = find.descendant(
        of: find.byKey(const ValueKey('more.capture')),
        matching: find.byKey(const ValueKey('more.capture.status')),
      );
      expect(t.widget<Text>(status).data, '3 to review');
      final color = t.widget<Text>(status).style!.color!;
      expect(color, scheme.onSurfaceVariant);
      expect(_contrast(color, scheme.surface), greaterThanOrEqualTo(4.5));
      expect(t.getRect(status).right, lessThanOrEqualTo(t.getRect(find.byKey(const ValueKey('more.capture'))).right));

      // Updates follow F7's change stream; nothing open hides the status.
      reads.counts = (open: 0, unread: 1);
      reads.changes.add(null);
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('more.capture.status')), findsNothing);
      // Capture not set up (null counts) shows no status either.
      reads.counts = (open: 1, unread: 0);
      reads.changes.add(null);
      await t.pumpAndSettle();
      expect(find.text('1 to review'), findsOneWidget);
      reads.counts = null;
      reads.changes.add(null);
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('more.capture.status')), findsNothing);
      // Only the Capture row carries a status.
      expect(find.textContaining('to review'), findsNothing);
    });
  }

  testWidgets('captureStatus text and no status without Capture reads', (t) async {
    await t.pumpWidget(host());
    await t.pumpAndSettle();
    expect(find.byKey(const ValueKey('more.capture.status')), findsNothing);
    expect(MoreScreen.captureStatus(null), isNull);
    expect(MoreScreen.captureStatus(0), isNull);
    expect(MoreScreen.captureStatus(12), '12 to review');
  });
}
