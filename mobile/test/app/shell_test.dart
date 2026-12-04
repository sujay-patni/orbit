import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/app/orbit_app.dart';
import 'package:orbit/app/orbit_runtime.dart';
import 'package:orbit/core/database/orbit_dao.dart';
import 'package:orbit/core/database/orbit_database.dart';
import 'package:orbit/core/design_system/components.dart' show OrbitTabStrip;
import 'package:orbit/core/design_system/display/help.dart' show HelpLink;
import 'package:orbit/core/design_system/page_frame.dart';
import 'package:orbit/core/platform/orbit_notifications.dart';
import 'package:orbit/core/platform/quick_entry.dart';
import 'package:orbit/core/preferences/key_value_store.dart';
import 'package:orbit/core/routing/navigation.dart';
import 'package:orbit/features/backup/data/restore_journal.dart';
import 'package:orbit/features/onboarding/domain/setup_progress.dart';
import 'package:orbit/features/onboarding/sample/sample_launcher.dart';
import 'package:orbit/features/security/domain/security_policy.dart';
import 'package:orbit/features/security/presentation/lock_controller.dart';
import 'package:orbit/features/security/presentation/security_host.dart';
import 'package:orbit/shared/ledger/data/ledger_store.dart' show Undo;
import 'package:orbit/shared/ledger/presentation/ledger_scope.dart';
import 'package:sqlite3/sqlite3.dart';

import '../support/ledger_fixture.dart';

final _roomSql = File('test/fixtures/legacy-schema-v13.sql').readAsStringSync();

class _Cipher implements JournalCipher {
  @override
  Future<Uint8List> open(Uint8List sealed) async => sealed.sublist(1);
  @override
  Future<Uint8List> seal(Uint8List plain) async => Uint8List.fromList([1, ...plain]);
}

class FakePrivacy implements WindowPrivacy {
  final captures = <CapturePolicy>[];
  int clock = 0, movedToBack = 0;
  VoidCallback? screenOff;
  @override
  Future<void> setCapture(CapturePolicy policy) async => captures.add(policy);
  @override
  Future<void> revealCover() async {}
  @override
  Future<bool> deviceLocked() async => false;
  @override
  Future<int> elapsedRealtime() async => clock;
  @override
  Future<int> sdkInt() async => 35;
  @override
  Future<void> moveTaskToBack() async => movedToBack++;
  @override
  set onScreenOff(VoidCallback callback) => screenOff = callback;
}

class FakeAuth implements Authenticator {
  bool answer = true;
  int calls = 0;
  @override
  Future<bool> authenticate() async {
    calls++;
    return answer;
  }
}

class FakeEntries implements QuickEntryLaunches {
  final events = StreamController<void>.broadcast(sync: true);
  QuickEntryRequest? pending;
  final consumed = <String>[];
  @override
  Stream<void> get changes => events.stream;
  void launch(String id, String kind) {
    pending = QuickEntryRequest(id, kind, 'LAUNCHER');
    events.add(null);
  }

  @override
  Future<QuickEntryRequest?> peek() async => pending;
  @override
  Future<void> acknowledge(String id) async {
    consumed.add(id);
    if (pending?.id == id) pending = null;
  }
}

class FakeTaps implements NotificationTaps {
  final events = StreamController<void>.broadcast(sync: true);
  NotificationTap? pending;
  final consumed = <String>[];
  @override
  Stream<void> get changes => events.stream;
  void tap(String id, String? route) {
    pending = NotificationTap(id, OrbitNotificationChannel.budgets, route);
    events.add(null);
  }

  @override
  Future<NotificationTap?> peek() async => pending;
  @override
  Future<void> acknowledge(String id) async {
    consumed.add(id);
    if (pending?.id == id) pending = null;
  }
}

void main() {
  late Directory tmp;
  late OrbitDatabase db;
  late OrbitRuntime runtime;
  late MemoryKeyValueStore securityFile;
  late FakePrivacy privacy;
  late FakeAuth auth;
  late FakeEntries entries;
  late FakeTaps taps;

  Future<void> boot(
    WidgetTester tester, {
    SecurityPolicy? policy,
    NotificationTap? pendingTap,
    SetupProgress? setupProgress,
    SampleLauncher? sampleLauncher,
    bool sampleMode = false,
  }) async {
    await tester.runAsync(() async {
      tmp = Directory.systemTemp.createTempSync('orbit_shell');
      final raw = sqlite3.open('${tmp.path}/orbit.db');
      for (final line in _roomSql.split('\n')) {
        if (line.startsWith('CREATE') || line.startsWith('INSERT')) raw.execute(line);
      }
      raw.execute('PRAGMA user_version = 13');
      raw.close();
      db = OrbitDatabase(NativeDatabase(File('${tmp.path}/orbit.db')));
      runtime = await OrbitRuntime.create(
        db,
        tmp,
        // Investments on, so the shell shows all four tabs (a fresh install starts with it off: F8 D3).
        settingsFile: MemoryKeyValueStore({'modules': 'investments:on'}),
        backupPrefs: MemoryKeyValueStore(),
        sampleMode: sampleMode,
        cipher: _Cipher(),
      );
      await runtime.start();
      if (setupProgress != null) {
        await OrbitDao(db).replaceAll(Fx.ledger());
        await runtime.settingsStore.saveSetupProgress(setupProgress.encode());
      }
      securityFile = MemoryKeyValueStore();
      if (policy != null) await SecurityPreferences(securityFile).save(policy);
    });
    entries = FakeEntries();
    taps = FakeTaps()..pending = pendingTap;
    privacy = FakePrivacy();
    auth = FakeAuth();
    await tester.pumpWidget(
      OrbitApp(
        runtime: runtime,
        securityPreferences: SecurityPreferences(securityFile),
        privacy: privacy,
        authenticator: auth,
        quickEntries: entries,
        notificationTaps: taps,
        offerSetup: setupProgress != null || sampleLauncher != null,
        sampleLauncher: sampleLauncher,
      ),
    );
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pumpAndSettle();
  }

  tearDown(() async {
    await entries.events.close();
    await taps.events.close();
    await db.close();
    tmp.deleteSync(recursive: true);
  });

  OrbitNavigator nav(WidgetTester t) => t.widget<OrbitShell>(find.byType(OrbitShell, skipOffstage: false).last).nav;
  Finder tab(String label) => find.bySemanticsLabel(label);

  testWidgets('route Help opens the shipped article and preserves crowded and explicit actions', (t) async {
    // Tall enough that each screen's lazy list builds its trailing Learn more link without scrolling.
    t.view.physicalSize = const Size(800, 4000);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await boot(t);
    final navigator = nav(t);
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
    await t.pumpAndSettle();

    expect(find.byTooltip('Edit Home'), findsOneWidget);
    expect(find.byTooltip('Search transactions'), findsOneWidget);
    expect(find.byTooltip('Hide amounts'), findsOneWidget);
    expect(find.byTooltip('Help'), findsNothing, reason: "Home's toolbar is full.");

    unawaited(navigator.push<void>('privacy'));
    await t.pumpAndSettle();
    expect(find.byTooltip('Help'), findsOneWidget);
    await t.tap(find.byTooltip('Help'));
    await t.pumpAndSettle();
    expect(navigator.current, 'help/privacy-lock');
    expect(find.text('App lock and screen privacy'), findsOneWidget);
    expect(find.byTooltip('Help'), findsNothing);

    navigator.key.currentState!.pop();
    await t.pumpAndSettle();
    expect(find.byTooltip('Help'), findsOneWidget);

    unawaited(navigator.push<void>('settings'));
    await t.pumpAndSettle();
    expect(find.byTooltip('Settings help'), findsOneWidget);
    expect(find.byTooltip('Help'), findsNothing);
    await t.tap(find.byTooltip('Settings help'));
    await t.pumpAndSettle();
    expect(navigator.current, 'help/currency-format');

    navigator.openMoney(OrbitRoutes.accounts);
    await t.pumpAndSettle();
    expect(find.byTooltip('Total stats'), findsOneWidget);
    await t.tap(find.byTooltip('More'));
    await t.pumpAndSettle();
    expect(find.text('Modify Orders'), findsOneWidget);
    await t.tap(find.text('Help'));
    await t.pumpAndSettle();
    expect(navigator.current, 'help/accounts-add');

    unawaited(navigator.push<void>('capture'));
    await t.pumpAndSettle();
    expect(find.text('Capture is turned off.'), findsOneWidget);
    expect(find.byTooltip('Help'), findsNothing);
    navigator.key.currentState!.pop();
    await t.pumpAndSettle();

    // F9 r4 §8.3: older toolbars reach their article without adding a direct slot. This stays in
    // the first Help test: the Help metadata is cached per asset bundle for the test isolate.
    // The ledger and Help metadata load asynchronously; wait for the screen's list before scrolling.
    Future<void> ready(Finder finder) async {
      for (var i = 0; i < 40 && finder.evaluate().isEmpty; i++) {
        await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
        await t.pumpAndSettle();
      }
      expect(finder, findsWidgets);
    }

    // Help metadata is cached per asset bundle across tests; wait until this shell has its resolver.
    for (var i = 0; i < 40; i++) {
      final shell = t.widget<OrbitShell>(find.byType(OrbitShell, skipOffstage: false).last);
      if (shell.helpTopicForRoute != null) break;
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await t.pumpAndSettle();
    }
    expect(t.widget<OrbitShell>(find.byType(OrbitShell, skipOffstage: false).last).helpTopicForRoute, isNotNull);

    Future<void> learnMore(String route, String article, String topic) async {
      unawaited(navigator.push<void>(route));
      await t.pumpAndSettle();
      // Short synthetic screens build their whole list, so the link exists before it is scrolled to.
      await ready(find.text('Learn more', skipOffstage: false));
      expect(find.byTooltip('Help'), findsNothing, reason: route);
      await t.ensureVisible(find.text('Learn more', skipOffstage: false));
      await t.pumpAndSettle();
      expect(t.widget<HelpLink>(find.byType(HelpLink)).topic, topic, reason: route);
      await t.tap(find.text('Learn more'));
      await t.pumpAndSettle();
      expect(navigator.current, 'help/$article', reason: route);
      navigator.key.currentState!.pop();
      await t.pumpAndSettle();
      expect(navigator.current, route);
      navigator.key.currentState!.pop();
      await t.pumpAndSettle();
    }

    await learnMore('stats', 'stats-overview', 'Stats');
    await learnMore('totalstats', 'stats-overview', 'Stats');
    await learnMore('filter/2026-11', 'money-search', 'filters and search');
    await learnMore('investments', 'investments-enable', 'investments');

    Future<void> overflow(String route, String article) async {
      unawaited(navigator.push<void>(route));
      await t.pumpAndSettle();
      expect(find.byTooltip('Help'), findsNothing, reason: route);
      await t.tap(find.byTooltip('More options'));
      await t.pumpAndSettle();
      await t.tap(find.text('Help'));
      await t.pumpAndSettle();
      expect(navigator.current, 'help/$article', reason: route);
      navigator.key.currentState!.pop();
      await t.pumpAndSettle();
      expect(navigator.current, route);
      navigator.key.currentState!.pop();
      await t.pumpAndSettle();
    }

    await overflow('budgets', 'budgets-alerts');
    await overflow('memo/new', 'money-memos');
    navigator.openMoney('txs');
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('More options'));
    await t.pumpAndSettle();
    expect(find.text('Bookmarks'), findsOneWidget);
    await t.tap(find.text('Help'));
    await t.pumpAndSettle();
    expect(navigator.current, 'help/money-views');
  });

  testWidgets('startup resumes setup with committed account and category rows still present', (t) async {
    await boot(t, setupProgress: SetupProgress.start().advance(SetupStep.features));
    expect(nav(t).current, 'setup');
    expect(find.text('Features'), findsOneWidget);
    expect(find.text('Welcome'), findsNothing);
    expect(await t.runAsync(runtime.settingsStore.setupDone), isFalse);
  });

  SampleLauncher launcher(void Function(String? value) write) => SampleLauncher(
    sampleDatabase: File('unused-sample.db'),
    sampleFiles: Directory('unused-sample'),
    readMarker: () async => null,
    writeMarker: (value) async => write(value),
    clearSampleSettings: () async {},
    resumeRealSetup: () async {},
  );

  testWidgets('Welcome stages sample entry and shows a close-and-reopen screen', (t) async {
    String? marker;
    await boot(t, sampleLauncher: launcher((value) => marker = value));
    expect(find.text('Welcome'), findsOneWidget);
    await t.tap(find.text('Try sample data'));
    await t.pumpAndSettle();
    expect(SampleProfile.decode(marker!).currency.code, isNotEmpty);
    expect(find.text('Close and reopen Orbit to try sample data.'), findsOneWidget);
    expect(find.text('Close Orbit'), findsOneWidget);
    expect(find.byType(OrbitShell), findsNothing);
  });

  testWidgets('sample shell refuses backup, capture and agents and confirms discard', (t) async {
    String? marker;
    await boot(t, sampleMode: true, sampleLauncher: launcher((value) => marker = value));
    expect(find.text('Welcome'), findsNothing);
    expect(find.textContaining('Sample data ·'), findsOneWidget);
    nav(t).openTab('more');
    await t.pumpAndSettle();
    expect(nav(t).current, 'more');
    expect(find.textContaining('Sample data ·'), findsOneWidget);
    expect(find.text('Leave'), findsOneWidget);

    // Help uses OrbitScaffold and should still show exactly one banner.
    unawaited(nav(t).push<void>('help'));
    await t.pumpAndSettle();
    expect(find.textContaining('Sample data ·'), findsOneWidget);
    nav(t).key.currentState!.pop();
    await t.pumpAndSettle();

    for (final route in ['backup', 'capture/setup', 'agents', 'people/splitwise']) {
      unawaited(nav(t).push<void>(route));
      await t.pumpAndSettle();
      expect(find.text(sampleUnavailable), findsOneWidget);
      expect(find.textContaining('Sample data ·'), findsOneWidget);
      nav(t).key.currentState!.pop();
      await t.pumpAndSettle();
    }
    nav(t).openTab('money');
    await t.pumpAndSettle();
    await t.tap(find.descendant(of: find.byType(OrbitTabStrip), matching: find.text('Total')));
    await t.pumpAndSettle();
    final export = find.text('Export data (CSV for Excel)');
    final totals = find.byKey(const PageStorageKey('money.txs.total'));
    await t.scrollUntilVisible(
      export,
      200,
      scrollable: find.descendant(of: totals, matching: find.byType(Scrollable)),
    );
    await Scrollable.ensureVisible(t.element(export), alignment: 0.5);
    await t.pumpAndSettle();
    await t.tap(export);
    await t.pumpAndSettle();
    expect(find.text('Export failed: $sampleUnavailable'), findsOneWidget);

    await t.tap(find.text('Leave'));
    await t.pumpAndSettle();
    expect(find.text('Delete sample data and start setup?'), findsOneWidget);
    await t.tap(find.text('Cancel'));
    await t.pumpAndSettle();
    expect(marker, isNull);
    await t.tap(find.text('Leave'));
    await t.pumpAndSettle();
    await t.tap(find.widgetWithText(FilledButton, 'Leave'));
    await t.pumpAndSettle();
    expect(marker, 'discard');
    expect(find.text('Close and reopen Orbit to delete sample data and start setup.'), findsOneWidget);
  });

  testWidgets('quick entry over Home returns to Transactions and consumes once', (t) async {
    await boot(t);
    entries.launch('one', 'expense');
    await t.pumpAndSettle();
    expect(nav(t).routeNames, ['home', 'txs', 'edit/new?type=expense']);
    expect(entries.consumed, ['one']);
    entries.launch('one', 'expense');
    await t.pumpAndSettle();
    expect(nav(t).routeNames, ['home', 'txs', 'edit/new?type=expense']);
  });
  testWidgets('quick entry preserves an editor and its child screen', (t) async {
    await boot(t);
    unawaited(nav(t).push('edit/existing'));
    await t.pumpAndSettle();
    unawaited(nav(t).push('memo'));
    await t.pumpAndSettle();
    entries.launch('two', 'income');
    await t.pumpAndSettle();
    expect(nav(t).routeNames, ['home', 'edit/existing', 'memo']);
    expect(
      find.text('Your current entry is still open. Finish or discard it before starting another.'),
      findsOneWidget,
    );
    expect(entries.pending, isNull);
  });
  testWidgets('a notification tap opens its route once, behind the lock (R0b)', (t) async {
    await boot(t, policy: SecurityPolicy(lockEnabled: true));
    auth.answer = false;
    final host = t.state<SecurityHostState>(find.byType(SecurityHost));
    host.lockNow();
    await t.pumpAndSettle();
    taps.tap('n1', 'goals');
    await t.pumpAndSettle();
    expect(taps.consumed, isEmpty);
    auth.answer = true;
    await host.unlock();
    await t.pumpAndSettle();
    expect(nav(t).routeNames, ['home', 'goals']);
    expect(taps.consumed, ['n1']);
    taps.tap('n1', 'goals');
    await t.pumpAndSettle();
    expect(nav(t).routeNames, ['home', 'goals'], reason: 'the same tap opens once');
  });
  testWidgets('a cold notification tap is consumed when startup becomes ready', (t) async {
    await boot(t, pendingTap: const NotificationTap('cold', OrbitNotificationChannel.capture, 'goals'));
    expect(nav(t).routeNames, ['home', 'goals']);
    expect(taps.consumed, ['cold']);
    expect(taps.pending, isNull);
  });
  testWidgets('the latest notification tap wins while locked', (t) async {
    await boot(t, policy: SecurityPolicy(lockEnabled: true));
    auth.answer = false;
    final host = t.state<SecurityHostState>(find.byType(SecurityHost));
    host.lockNow();
    await t.pumpAndSettle();
    taps.tap('old', 'goals');
    taps.tap('latest', 'settings');
    await t.pumpAndSettle();
    expect(taps.consumed, isEmpty);
    auth.answer = true;
    await host.unlock();
    await t.pumpAndSettle();
    expect(nav(t).routeNames, ['home', 'settings']);
    expect(taps.consumed, ['latest']);
  });
  testWidgets('a notification tap keeps an open editor, and an unknown route just shows Orbit', (t) async {
    await boot(t);
    unawaited(nav(t).push('edit/existing'));
    await t.pumpAndSettle();
    taps.tap('n2', 'goals');
    await t.pumpAndSettle();
    expect(nav(t).routeNames, ['home', 'edit/existing']);
    expect(taps.pending, isNull);
    nav(t).key.currentState!.pop();
    await t.pumpAndSettle();
    taps.tap('n3', 'no-such-page');
    await t.pumpAndSettle();
    expect(nav(t).routeNames, ['home']);
    expect(taps.consumed, ['n2', 'n3']);
  });
  testWidgets('quick entry waits behind lock and latest request wins', (t) async {
    await boot(t, policy: SecurityPolicy(lockEnabled: true));
    // Lock after the initial successful authentication; do not auto-authenticate again.
    auth.answer = false;
    final host = t.state<SecurityHostState>(find.byType(SecurityHost));
    host.lockNow();
    await t.pumpAndSettle();
    entries.launch('old', 'expense');
    entries.launch('latest', 'transfer');
    await t.pumpAndSettle();
    expect(entries.consumed, isEmpty);
    expect(nav(t).routeNames, ['home']);
    auth.answer = true;
    await host.unlock();
    await t.pumpAndSettle();
    expect(nav(t).routeNames, ['home', 'txs', 'edit/new?type=transfer']);
    expect(entries.consumed, ['latest']);
  });
  testWidgets('openTx uses investment resolver and newTx encodes preset', (t) async {
    await boot(t);
    unawaited(nav(t).openTx('a/b'));
    await t.pumpAndSettle();
    expect(nav(t).current, 'edit/a%2Fb');
    unawaited(nav(t).newTx(preset: 'a & b', type: 'income'));
    await t.pumpAndSettle();
    final uri = Uri.parse(nav(t).current);
    expect(uri.queryParameters, {'preset': 'a & b', 'type': 'income'});
  });

  testWidgets('home opens with the tab bar; Money opens Transactions with the switch; Back hub', (tester) async {
    await boot(tester);
    expect(nav(tester).current, 'home');
    expect(tab('Investments'), findsOneWidget, reason: 'tab bar shown; real Home may also say Investments');
    await tester.tap(tab('Money'));
    await tester.pumpAndSettle();
    expect(nav(tester).routeNames, ['home', 'txs']);
    expect(find.text('Accounts'), findsOneWidget, reason: 'Money switch shown');
    await tester.tap(find.text('Accounts'));
    await tester.pumpAndSettle();
    expect(nav(tester).routeNames, ['home', 'accounts']);
    // Back on Accounts goes to Transactions, then Home.
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(nav(tester).routeNames, ['home', 'txs']);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(nav(tester).routeNames, ['home']);
    // The Money tab reopens the last Money page.
    await tester.tap(tab('Money'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Stats'));
    await tester.pumpAndSettle();
    await tester.tap(tab('Home'));
    await tester.pumpAndSettle();
    await tester.tap(tab('Money'));
    await tester.pumpAndSettle();
    expect(nav(tester).current, 'stats');
  });

  testWidgets('sub-pages: settings keeps the bar, search has none; tab stacks are restored', (tester) async {
    await boot(tester);
    await tester.tap(tab('More'));
    await tester.pumpAndSettle();
    unawaited(nav(tester).push('settings'));
    await tester.pumpAndSettle();
    expect(nav(tester).routeNames, ['home', 'more', 'settings']);
    expect(tab('Home'), findsOneWidget);
    unawaited(nav(tester).push('search'));
    await tester.pumpAndSettle();
    expect(tab('Home'), findsNothing, reason: 'search has no tab bar');
    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();
    // Leave More from Settings and come back: its stack is restored.
    await tester.tap(tab('Home'));
    await tester.pumpAndSettle();
    await tester.tap(tab('More'));
    await tester.pumpAndSettle();
    expect(nav(tester).routeNames, ['home', 'more', 'settings']);
    // Tapping the active tab on a sub-page returns to its root.
    await tester.tap(tab('More'));
    await tester.pumpAndSettle();
    expect(nav(tester).routeNames, ['home', 'more']);
  });

  testWidgets('hide amounts masks amounts and persists; undo snackbar', (tester) async {
    await boot(tester);
    final shellContext = tester.element(find.byType(Navigator).first);
    expect(AmountPrivacy.of(shellContext).show('₹1,23,456.00'), '₹1,23,456.00');
    await tester.tap(find.byTooltip('Hide amounts'));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
    await tester.pumpAndSettle();
    expect(AmountPrivacy.of(shellContext).show('₹1,23,456.00'), '••••');
    expect(await tester.runAsync(() => SecurityPreferences(securityFile).load().then((p) => p.hideAmounts)), isTrue);
    await tester.tap(tab('Money'));
    await tester.pumpAndSettle();
    var undone = false;
    OrbitShell.showUndo(shellContext, 'Deleted ₹12.05', () => undone = true);
    await tester.pumpAndSettle();
    expect(find.text('Saved'), findsOneWidget, reason: 'amount messages become "Saved" while hidden');
    expect(find.text('Undo'), findsOneWidget);
    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();
    expect(undone, isTrue);
  });

  testWidgets('undo snackbars time out after 4 s (F1 PLAN §14)', (tester) async {
    await boot(tester);
    final shellContext = tester.element(find.byType(Navigator).first);
    var undone = false;
    OrbitShell.showUndo(shellContext, 'Category deleted', () => undone = true);
    await tester.pumpAndSettle();
    expect(find.text('Category deleted'), findsOneWidget);
    await tester.pump(const Duration(seconds: 4));
    await tester.pumpAndSettle();
    expect(find.text('Category deleted'), findsNothing);
    expect(undone, isFalse);

    // The app's ledger Undo: a timeout also forgets the pending undo.
    final store = LedgerScope.read(shellContext);
    var ran = 0;
    final u = Undo('Entry deleted', 0, () async {
      ran++;
      return null;
    });
    store.undo.value = u;
    await tester.pumpAndSettle();
    expect(find.text('Entry deleted'), findsOneWidget);
    await tester.pump(const Duration(seconds: 4));
    await tester.pumpAndSettle();
    expect(find.text('Entry deleted'), findsNothing);
    expect(store.undo.value, isNull);
    expect(ran, 0);
  });

  testWidgets('lock: cold start is locked and prompts; success opens; screen off relocks', (tester) async {
    await boot(tester, policy: SecurityPolicy(lockEnabled: true));
    expect(auth.calls, 1, reason: 'auto-prompt once on lock');
    expect(nav(tester).current, 'home');
    expect(tester.state<SecurityHostState>(find.byType(SecurityHost)).contentAllowed, isTrue);
    auth.answer = false; // the automatic prompt after a relock is declined
    privacy.screenOff!();
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
    await tester.pumpAndSettle();
    expect(auth.calls, 2, reason: 'one automatic prompt per lock');
    expect(find.text('Orbit is locked'), findsOneWidget, reason: 'a cancelled prompt keeps it locked');
    expect(privacy.captures.last.secureWindow, isTrue);
    final prompts = auth.calls;
    await tester.binding.handlePopRoute();
    expect(privacy.movedToBack, 1, reason: 'Back on the lock gate leaves the app');
    auth.answer = true;
    await tester.tap(find.text('Unlock'));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
    await tester.pumpAndSettle();
    expect(auth.calls, prompts + 1);
    expect(nav(tester).current, 'home');
    expect(tester.state<SecurityHostState>(find.byType(SecurityHost)).contentAllowed, isTrue);
  });
}
