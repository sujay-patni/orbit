import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/core/design_system/components.dart';
import 'package:orbit/core/design_system/layout/orbit_scaffold.dart';
import 'package:orbit/core/design_system/page_frame.dart';
import 'package:orbit/core/platform/orbit_platform.dart';
import 'package:orbit/core/platform/quick_entry.dart';
import 'package:orbit/core/routing/navigation.dart';
import 'package:orbit/core/theme/theme.dart';
import 'package:orbit/features/backup/data/auto_backup.dart';
import 'package:orbit/features/security/presentation/security_host.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('quick-entry rejects foreign destinations and invalid tile kinds', () {
    for (final v in [
      null,
      <Object?, Object?>{},
      {'id': '1', 'kind': 'income', 'source': 'TILE'},
      {'id': '1', 'kind': 'account/id', 'source': 'LAUNCHER'},
      {'id': '1', 'kind': 'expense', 'source': 'external'},
    ]) {
      expect(QuickEntryRequest.parse(v), isNull);
    }
    expect(QuickEntryRequest.parse({'id': '1', 'kind': 'expense', 'source': 'TILE'})?.kind, 'expense');
    expect(QuickEntryRequest.parse({'id': '2', 'kind': 'transfer', 'source': 'LAUNCHER'})?.kind, 'transfer');
  });
  test('IPO editor hides tabs; detail retains tabs', () {
    expect(OrbitRoutes.showsBar('investments/ipo/new'), isFalse);
    expect(OrbitRoutes.showsBar('investments/ipo/abc'), isTrue);
  });
  testWidgets('bottom tab labels fit a narrow phone and keep full accessible targets', (t) async {
    t.view.physicalSize = const Size(1080, 2400);
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    for (final scale in [1.0, 3.0]) {
      final nav = OrbitNavigator((c, s) => PageFrame(route: s.name ?? 'home', child: const Text('Body')));
      final backup = ValueNotifier(const AutoBackupStatus());
      await t.pumpWidget(
        MaterialApp(
          key: ValueKey(scale),
          navigatorKey: nav.key,
          navigatorObservers: [nav.observer],
          onGenerateRoute: nav.route,
          onGenerateInitialRoutes: (_) => [nav.route(const RouteSettings(name: 'home'), instant: true)],
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(scale)),
            child: AmountPrivacy(
              hidden: false,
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
          ),
        ),
      );
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
      for (final label in ['Home', 'Money', 'Investments', 'More']) {
        expect(find.bySemanticsLabel(label), findsOneWidget);
        final target = find.ancestor(of: find.text(label), matching: find.byType(InkWell)).last;
        expect(t.getSize(target).height, greaterThanOrEqualTo(48));
      }
      await t.tap(find.bySemanticsLabel('Investments'));
      await t.pumpAndSettle();
      expect(nav.current, 'investments');
      expect(t.takeException(), isNull);
      await t.pumpWidget(const SizedBox());
      backup.dispose();
      nav.dispose();
    }
  });
  testWidgets('PageFrame and OrbitScaffold account for system and keyboard insets once', (t) async {
    t.view.physicalSize = const Size(360, 640);
    t.view.devicePixelRatio = 1;
    const safe = FakeViewPadding(left: 28, top: 24, bottom: 24);
    t.view.viewPadding = safe;
    t.view.padding = safe;
    addTearDown(t.view.reset);

    final nav = OrbitNavigator((_, _) => const SizedBox.shrink());
    final backup = ValueNotifier(const AutoBackupStatus());
    addTearDown(nav.dispose);
    addTearDown(backup.dispose);
    const bodyKey = ValueKey('body geometry');
    await t.pumpWidget(
      MaterialApp(
        home: AmountPrivacy(
          hidden: false,
          enabled: true,
          toggle: () {},
          child: OrbitShell(
            nav: nav,
            backupStatus: backup,
            openBackup: () {},
            hideBackupBanner: () {},
            leaveApp: () {},
            child: const PageFrame(
              route: 'search',
              ownsBar: false,
              child: OrbitScaffold(
                title: 'Search',
                leading: OrbitLeading.back,
                resizeForKeyboard: true,
                body: SizedBox.expand(key: bodyKey),
              ),
            ),
          ),
        ),
      ),
    );
    expect(t.getCenter(find.text('Search')).dx, 180);
    expect(t.getRect(find.byKey(bodyKey)), const Rect.fromLTRB(28, 24 + OrbitDimensions.headerHeight, 360, 616));

    t.view.viewInsets = const FakeViewPadding(bottom: 240);
    t.view.padding = const FakeViewPadding(left: 28, top: 24);
    await t.pumpAndSettle();
    expect(t.getRect(find.byKey(bodyKey)), const Rect.fromLTRB(28, 24 + OrbitDimensions.headerHeight, 360, 400));
    expect(t.takeException(), isNull);
  });
  testWidgets('toolbar accepts an interactive period title and keeps default titles', (t) async {
    var previous = 0, next = 0, opened = 0;
    Widget host(Widget? content) => MaterialApp(
      home: AmountPrivacy(
        hidden: false,
        enabled: true,
        toggle: () {},
        child: Scaffold(
          body: OrbitTopBar(title: 'Transactions', titleContent: content),
        ),
      ),
    );
    await t.pumpWidget(
      host(PeriodBar(label: 'November 2026', onPrev: () => previous++, onNext: () => next++, onTitle: () => opened++)),
    );
    expect(find.text('Transactions'), findsNothing);
    await t.tap(find.byIcon(Icons.chevron_left));
    await t.tap(find.byIcon(Icons.chevron_right));
    await t.tap(find.text('November 2026'));
    expect([previous, next, opened], [1, 1, 1]);
    expect(find.byTooltip('Hide amounts'), findsOneWidget);
    expect(t.takeException(), isNull);
    await t.pumpWidget(host(null));
    expect(find.text('Transactions'), findsOneWidget);
    expect(find.text('November 2026'), findsNothing);
  });
  testWidgets('dense period toolbar fits 360dp at normal and enlarged text', (t) async {
    t.view.physicalSize = const Size(360, 640);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    for (final scale in [1.0, 3.0]) {
      var previous = 0, next = 0, opened = 0;
      await t.pumpWidget(
        MaterialApp(
          builder: (c, child) => MediaQuery(
            data: MediaQuery.of(c).copyWith(textScaler: TextScaler.linear(scale)),
            child: child!,
          ),
          home: AmountPrivacy(
            hidden: false,
            enabled: true,
            toggle: () {},
            child: Scaffold(
              body: OrbitTopBar(
                title: '',
                titleContent: PeriodBar(
                  label: 'Nov 2026',
                  onPrev: () => previous++,
                  onNext: () => next++,
                  onTitle: () => opened++,
                ),
                actions: [
                  IconButton(tooltip: 'Bookmarks', onPressed: () {}, icon: const Icon(Icons.bookmark_outline)),
                  IconButton(tooltip: 'Search', onPressed: () {}, icon: const Icon(Icons.search)),
                  IconButton(tooltip: 'Filter', onPressed: () {}, icon: const Icon(Icons.filter_list)),
                ],
              ),
            ),
          ),
        ),
      );
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
      final prev = find.bySemanticsLabel('Previous'), after = find.bySemanticsLabel('Next');
      final caption = find.ancestor(of: find.text('Nov 2026'), matching: find.byType(GestureDetector)).first;
      Finder action(String label) => find.ancestor(of: find.byTooltip(label), matching: find.byType(IconButton)).first;
      for (final control in [
        prev,
        after,
        caption,
        action('Bookmarks'),
        action('Search'),
        action('Filter'),
        action('Hide amounts'),
      ]) {
        expect(t.getSize(control).height, greaterThanOrEqualTo(48));
        if (control != caption) expect(t.getSize(control).width, greaterThanOrEqualTo(48));
      }
      expect(t.getRect(prev).right, lessThanOrEqualTo(t.getRect(caption).left));
      expect(t.getRect(caption).right, lessThanOrEqualTo(t.getRect(after).left));
      expect(t.getRect(after).right, lessThanOrEqualTo(t.getRect(action('Bookmarks')).left));
      await t.tap(prev);
      await t.tap(after);
      await t.tap(find.text('Nov 2026'));
      expect([previous, next, opened], [1, 1, 1]);
      expect(t.takeException(), isNull);
    }
  });
  testWidgets('toolbar Back override does not intercept system Back', (t) async {
    var calls = 0;
    await t.pumpWidget(
      MaterialApp(
        builder: (c, child) => AmountPrivacy(hidden: false, enabled: true, toggle: () {}, child: child!),
        home: Builder(
          builder: (c) => Scaffold(
            body: TextButton(
              onPressed: () {
                Navigator.of(c).push(
                  MaterialPageRoute<void>(
                    builder: (_) => Scaffold(
                      body: OrbitTopBar(title: 'Manage accounts', back: true, onBack: () => calls++),
                    ),
                  ),
                );
              },
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    );
    await t.tap(find.text('Open'));
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('Back'));
    await t.pumpAndSettle();
    expect(calls, 1);
    expect(find.text('Manage accounts'), findsOneWidget);
    await t.binding.handlePopRoute();
    await t.pumpAndSettle();
    expect(calls, 1);
    expect(find.text('Manage accounts'), findsNothing);
    expect(find.text('Open'), findsOneWidget);
  });
  testWidgets('editor reveals locally while its parent stays masked', (t) async {
    await t.pumpWidget(
      MaterialApp(
        home: AmountPrivacy(
          hidden: true,
          enabled: true,
          toggle: () {},
          child: Scaffold(
            body: Column(
              children: [
                Builder(builder: (c) => Text(AmountPrivacy.of(c).show('parent amount'))),
                Expanded(
                  child: AmountEditorReveal(
                    child: Builder(builder: (c) => Text(AmountPrivacy.of(c).show('editor amount'))),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    expect(find.text('parent amount'), findsNothing);
    expect(find.text('editor amount'), findsOneWidget);
    expect(find.text('Amounts are visible while editing.'), findsOneWidget);
  });
  testWidgets('nullable picker returns the None option', (t) async {
    String? picked = 'before';
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Picker<String?>(
            label: 'Account',
            shown: 'Cash',
            options: const [(null, 'None'), ('cash', 'Cash')],
            onPick: (v) => picked = v,
          ),
        ),
      ),
    );
    await t.tap(find.byType(TextFormField));
    await t.pumpAndSettle();
    await t.tap(find.text('None'));
    await t.pumpAndSettle();
    expect(picked, isNull);
  });
  test('platform dispatch keeps screen-off and quick-entry events together', () async {
    var screenOff = 0, entries = 0;
    final privacy = AndroidWindowPrivacy()..onScreenOff = () => screenOff++;
    final sub = AndroidQuickEntryLaunches().changes.listen((_) => entries++);
    addTearDown(sub.cancel);
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    Future<void> send(String method) async {
      await messenger.handlePlatformMessage(
        'app.orbit/platform',
        const StandardMethodCodec().encodeMethodCall(MethodCall(method)),
        (_) {},
      );
    }

    await send('quickEntry');
    await send('screenOff');
    expect(entries, 1);
    expect(screenOff, 1);
    // The callback remains replaceable after installing the quick-entry listener.
    privacy.onScreenOff = () => screenOff += 2;
    await send('screenOff');
    expect(screenOff, 3);
  });
  test('document wrappers preserve bytes, cancellation and errors', () async {
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    final calls = <MethodCall>[];
    messenger.setMockMethodCallHandler(OrbitPlatform.channel, (call) async {
      calls.add(call);
      if (call.method == 'openDocument') {
        return {
          'name': 'sample.orbk',
          'data': Uint8List.fromList([1, 2, 3]),
        };
      }
      if (call.method == 'createDocument') return true;
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(OrbitPlatform.channel, null));
    final doc = await OrbitPlatform.openDocument();
    expect(doc!.name, 'sample.orbk');
    expect(doc.bytes, [1, 2, 3]);
    expect(await OrbitPlatform.createDocument('test.csv', doc.bytes, mimeType: 'text/csv'), isTrue);
    expect((calls.last.arguments as Map<Object?, Object?>)['data'], [1, 2, 3]);
    expect(await OrbitPlatform.pickBackupFolder(), isNull);
    await OrbitPlatform.openDeviceSecuritySettings();
    messenger.setMockMethodCallHandler(OrbitPlatform.channel, (_) async => null);
    expect(await OrbitPlatform.openDocument(), isNull);
    expect(await OrbitPlatform.createDocument('x', Uint8List(0)), isFalse);
    messenger.setMockMethodCallHandler(OrbitPlatform.channel, (_) async => throw PlatformException(code: 'document'));
    await expectLater(OrbitPlatform.openDocument(), throwsA(isA<PlatformException>()));
  });
}
