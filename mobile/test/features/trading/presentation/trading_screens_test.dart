import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/app/orbit_runtime.dart';
import 'package:orbit/app/route_table.dart';
import 'package:orbit/core/design_system/page_frame.dart';
import 'package:orbit/core/routing/navigation.dart';
import 'package:orbit/core/theme/theme.dart';
import 'package:orbit/features/backup/data/auto_backup.dart';
import 'package:orbit/features/trading/data/trading_guard.dart';
import 'package:orbit/features/trading/data/trading_repository.dart';
import 'package:orbit/features/trading/domain/engine/fill.dart';
import 'package:orbit/features/trading/presentation/trading_routes.dart';
import 'package:orbit/shared/ledger/data/ledger_store.dart';
import 'package:orbit/shared/ledger/presentation/ledger_scope.dart';

import '../../../support/ledger_fixture.dart';
import '../data/trading_records_test.dart' as fx;

void main() {
  late TestLedger l;
  late TradingRepository repo;
  late OrbitNavigator nav;
  late ValueNotifier<bool> hidden;
  late ValueNotifier<AutoBackupStatus> backup;
  void screenTest(String name, Future<void> Function(WidgetTester) body) {
    testWidgets(name, (tester) async {
      try {
        await body(tester);
      } finally {
        await tester.pumpWidget(const SizedBox());
        await tester.pump(); // Drift schedules stream cancellation in the widget's timer zone.
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 80)));
        await tester.pumpAndSettle();
        nav.dispose();
        hidden.dispose();
        backup.dispose();
        await tester.runAsync(l.close);
      }
    });
  }

  Future<void> flush(WidgetTester tester) async {
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 20));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
    }
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  }

  Future<T?> drive<T>(WidgetTester tester, Future<T> Function() action) async {
    var done = false;
    T? value;
    Object? error;
    unawaited(
      action().then(
        (v) {
          value = v;
          done = true;
        },
        onError: (Object e) {
          error = e;
          done = true;
        },
      ),
    );
    for (var i = 0; i < 60 && !done; i++) {
      await tester.pump(const Duration(milliseconds: 20));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
    }
    expect(done, isTrue, reason: 'Database operation must finish while the test drives both timer zones');
    if (error != null) Error.throwWithStackTrace(error!, StackTrace.current);
    return value;
  }

  Future<void> boot(WidgetTester tester, {String route = 'trading', bool seed = true, bool masked = false}) async {
    await tester.runAsync(() async {
      l = await TestLedger.open(data: Fx.ledger(categories: fx.categories));
      l.store.guards = CompositeGuards([TradingGuards(l.db)]);
      repo = TradingRepository(l.store);
      if (seed) expect(await repo.saveSetup(0, fx.setup), isA<Saved>());
    });
    hidden = ValueNotifier(masked);
    backup = ValueNotifier(const AutoBackupStatus());
    nav = OrbitNavigator((c, s) {
      final match = RouteTable.matchIn(tradingRoutes, s);
      return match == null ? Scaffold(body: Text('Destination ${s.name}')) : match.$1(c, match.$2);
    });
    await tester.pumpWidget(
      MaterialApp(
        theme: orbitTheme(),
        navigatorKey: nav.key,
        navigatorObservers: [nav.observer],
        onGenerateRoute: nav.route,
        builder: (c, child) => ValueListenableBuilder<bool>(
          valueListenable: hidden,
          builder: (c, mask, _) => AmountPrivacy(
            hidden: mask,
            enabled: true,
            toggle: () => hidden.value = !mask,
            child: OrbitShell(
              nav: nav,
              backupStatus: backup,
              openBackup: () {},
              hideBackupBanner: () {},
              leaveApp: () {},
              child: LedgerScope(store: l.store, child: child!),
            ),
          ),
        ),
      ),
    );
    unawaited(nav.push<void>('investments'));
    await flush(tester);
    unawaited(nav.push<void>(route));
    await flush(tester);
  }

  Future<void> reveal(WidgetTester tester, Finder target) async {
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pumpAndSettle();
    if (target.evaluate().isEmpty) {
      await tester.scrollUntilVisible(
        target,
        300,
        scrollable: find.byWidgetPredicate((w) => w is Scrollable && w.axisDirection == AxisDirection.down).last,
        maxScrolls: 30,
      );
    }
    await tester.ensureVisible(target);
    await tester.pumpAndSettle();
  }

  Future<void> pick(WidgetTester tester, String label, String value) async {
    final f = find.byTooltip('Choose $label');
    await reveal(tester, f);
    await tester.tap(f);
    await tester.pumpAndSettle();
    await tester.tap(find.text(value).last);
    await tester.pumpAndSettle();
  }

  Future<void> enter(WidgetTester tester, String label, String value) async {
    final f = find.byKey(ValueKey(label));
    await reveal(tester, f);
    await tester.enterText(f, value);
  }

  Future<void> save(WidgetTester tester) async {
    final f = find.byKey(const ValueKey('saveTradingFill'));
    await reveal(tester, f);
    await tester.tap(f);
    await flush(tester);
  }

  screenTest('real setup form explicitly selects wallet and three categories', (tester) async {
    await boot(tester, route: 'trading/setup', seed: false);
    await tester.tap(find.text('New trading setup'));
    await tester.pumpAndSettle();
    await pick(tester, 'INR wallet', 'Bank');
    await pick(tester, 'Profit category', 'Trading profit');
    await pick(tester, 'Loss category', 'Trading loss');
    await pick(tester, 'Charges category', 'Trading charges');
    final button = find.text('Save trading setup');
    await reveal(tester, button);
    await tester.tap(button);
    await flush(tester);
    final data = await drive(tester, repo.readScreen);
    expect(data!.snapshot.setups.values.single.walletAccountId, 'bank');
    expect(data.snapshot.fills, isEmpty);
  });
  screenTest('form adds actual close, edit rederives money, whole Trash and restore', (tester) async {
    await boot(tester, masked: true);
    await drive(
      tester,
      () => repo.recordFill(0, fx.setup, fx.fill('buy', Side.buy, '100', quantity: '10', charges: 100)),
    );
    unawaited(nav.push<void>('trading/new'));
    await flush(tester);
    expect(find.text('Amounts are visible while editing.'), findsOneWidget);
    await pick(tester, 'Trading setup', 'Bank');
    await enter(tester, 'Symbol', 'RELIANCE');
    await pick(tester, 'Side', 'Sell');
    await enter(tester, 'Quantity (units)', '10');
    await enter(tester, 'Price (rupees)', '110');
    await save(tester);
    expect(nav.current, 'trading/new');
    expect(find.textContaining('Enter actual charges'), findsWidgets);
    await enter(tester, 'Actual charges (rupees)', '2.50');
    await save(tester);
    expect(nav.current, 'trading');
    var data = (await drive(tester, repo.readScreen))!;
    final sell = data.snapshot.activeFills.singleWhere((r) => r.id != 'buy');
    expect(data.snapshot.matched('broker').positions.single.realisedNetPaise, 9650);
    expect(data.ledger.txs.where((t) => t.categoryId == 'profit').single.amount, 10000);
    unawaited(nav.push<void>('trading/fill/${sell.id}'));
    await flush(tester);
    expect(find.byKey(const ValueKey('Symbol')), findsNothing);
    await enter(tester, 'Price (rupees)', '120');
    await save(tester);
    data = (await drive(tester, repo.readScreen))!;
    expect(data.snapshot.matched('broker').positions.single.realisedNetPaise, 19650);
    final position = data.snapshot.matched('broker').positions.single;
    unawaited(nav.push<void>('trading/position/${position.id}'));
    await flush(tester);
    expect(find.text('₹120'), findsNothing);
    expect(find.text(AmountPrivacy.placeholder), findsWidgets);
    final trash = find.text('Delete whole fill').last;
    await tester.ensureVisible(trash);
    await tester.tap(trash);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Move to Deleted'));
    await flush(tester);
    expect(nav.current, 'trading');
    unawaited(nav.push<void>('trading/deleted'));
    await flush(tester);
    await tester.tap(find.text('Restore whole fill'));
    await flush(tester);
    data = (await drive(tester, repo.readScreen))!;
    expect(data.snapshot.deletedFills, isEmpty);
    expect(data.snapshot.matched('broker').positions.single.realisedNetPaise, 19650);
  });
  screenTest('scalar draft survives tab recreation and stale generation refuses without replacing it', (tester) async {
    await boot(tester, route: 'trading/new');
    await pick(tester, 'Trading setup', 'Bank');
    await enter(tester, 'Symbol', 'TCS');
    await enter(tester, 'Quantity (units)', '3');
    await enter(tester, 'Price (rupees)', '200');
    await enter(tester, 'Actual charges (rupees)', '0');
    nav.openTab('more');
    await flush(tester);
    nav.openTab('investments');
    await flush(tester);
    expect(nav.current, 'trading/new');
    expect(tester.widget<TextField>(find.byKey(const ValueKey('Symbol'))).controller!.text, 'TCS');
    await drive(tester, () => l.simulateRestore(Fx.ledger(categories: fx.categories)));
    await flush(tester);
    await save(tester);
    expect(nav.current, 'trading/new');
    expect(find.text(LedgerStore.replacedMessage), findsOneWidget);
    expect(tester.widget<TextField>(find.byKey(const ValueKey('Price (rupees)'))).controller!.text, '200');
    expect((await drive(tester, repo.load))!.fills, isEmpty);
    nav.key.currentState!.pop();
    await flush(tester);
    unawaited(nav.push<void>('trading/new'));
    await flush(tester);
    expect(tester.widget<TextField>(find.byKey(const ValueKey('Symbol'))).controller!.text, isEmpty);
  });
  screenTest('damaged own rows are unavailable rather than an empty trading list', (tester) async {
    await boot(tester);
    await drive(tester, () => l.db.customStatement("UPDATE trading_records SET json='{}'"));
    unawaited(nav.push<void>('trading'));
    await flush(tester);
    expect(find.textContaining('unavailable'), findsOneWidget);
    expect(find.text('Set up trading'), findsNothing);
    expect(find.text('No open positions'), findsNothing);
  });
  screenTest('readiness closure hides data, reopening recovers; delivery stays in Holdings', (tester) async {
    await boot(tester, route: 'trading/new');
    await enter(tester, 'Symbol', 'TCS');
    l.runtime.startup.value = const StartupRecovering();
    await flush(tester);
    expect(find.textContaining('unavailable'), findsOneWidget);
    expect(find.byKey(const ValueKey('Symbol')), findsNothing);
    l.runtime.startup.value = const StartupReady();
    await flush(tester);
    expect(tester.widget<TextField>(find.byKey(const ValueKey('Symbol'))).controller!.text, 'TCS');
    await pick(tester, 'Product', 'Carry overnight');
    final button = find.byKey(const ValueKey('saveTradingFill'));
    await reveal(tester, button);
    expect(tester.widget<FilledButton>(button).onPressed, isNull);
    expect(find.text('Open Holdings'), findsOneWidget);
    expect((await drive(tester, repo.load))!.fills, isEmpty);
    expect(RouteTable.specIn(tradingRoutes, 'trading/new').bar, isFalse);
    expect(RouteTable.specIn(tradingRoutes, 'trading/position/a').bar, isTrue);
  });
}
