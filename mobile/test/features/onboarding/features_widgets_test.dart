import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/core/design_system/page_frame.dart';
import 'package:orbit/core/modules/module_scope.dart';
import 'package:orbit/core/modules/module_state.dart';
import 'package:orbit/core/routing/navigation.dart';
import 'package:orbit/features/backup/data/auto_backup.dart';
import 'package:orbit/features/help/domain/help_article.dart';
import 'package:orbit/features/help/presentation/help_screens.dart';
import 'package:orbit/features/onboarding/presentation/features_screen.dart';
import 'package:orbit/features/onboarding/presentation/setup_screen.dart';
import 'package:orbit/shared/ledger/domain/ledger_view.dart';
import 'package:orbit/shared/ledger/presentation/ledger_scope.dart';
import 'package:orbit/shared/prerequisites/prereq_rules.dart';
import 'package:orbit/shared/prerequisites/prereq_widgets.dart';

import '../../support/design_host.dart';
import '../../support/ledger_fixture.dart';
import '../../support/orbit_guidelines.dart';

void _compactPhone(WidgetTester t) {
  t.view.physicalSize = const Size(360, 800);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
}

Widget _shellHost(OrbitNavigator nav, String initialRoute) {
  final backup = ValueNotifier(const AutoBackupStatus());
  addTearDown(backup.dispose);
  addTearDown(nav.dispose);
  return designHost(
    AmountPrivacy(
      hidden: false,
      enabled: true,
      toggle: () {},
      child: OrbitShell(
        nav: nav,
        backupStatus: backup,
        openBackup: () {},
        hideBackupBanner: () {},
        leaveApp: () {},
        child: Navigator(
          key: nav.key,
          observers: [nav.observer],
          initialRoute: initialRoute,
          onGenerateRoute: (settings) => nav.route(settings),
        ),
      ),
    ),
    textScale: 1.3,
  );
}

Future<void> _waitFor(WidgetTester t, Finder target) async {
  for (var i = 0; i < 100 && target.evaluate().isEmpty; i++) {
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
    await t.pump(const Duration(milliseconds: 10));
  }
  expect(target, findsOneWidget);
  await t.pumpAndSettle();
}

void main() {
  testWidgets('first-run setup completes every step at 360 dp, font 1.3', (t) async {
    _compactPhone(t);
    final ledger = (await t.runAsync(
      () => TestLedger.open(
        data: Fx.ledger(txs: [], categories: []).copyWith(accounts: [], groups: [], tags: []),
      ),
    ))!;
    addTearDown(ledger.close);
    final nav = OrbitNavigator(
      (_, settings) =>
          settings.name == SetupScreen.route ? const SetupScreen(regionCode: 'DE') : const Scaffold(body: Text('Home')),
    );

    await t.pumpWidget(LedgerScope(store: ledger.store, child: _shellHost(nav, 'home')));
    unawaited(nav.push<void>(SetupScreen.route));
    await t.pumpAndSettle();

    for (final (title, action, next) in [
      ('Welcome', 'Set up Orbit', 'Your currency'),
      ('Your currency', 'Continue', 'Number format'),
      ('Number format', 'Continue', 'Your accounts'),
      ('Your accounts', 'Continue', 'Categories'),
      ('Categories', 'Continue', 'Features'),
      ('Features', 'Continue', "You're ready"),
      ("You're ready", 'Go to Home', 'Home'),
    ]) {
      expect(find.text(title), findsOneWidget);
      await expectMeetsOrbitGuidelines(t);
      await t.tap(find.text(action));
      await t.pump();
      await _waitFor(t, find.text(next));
    }
    expect(ledger.store.state.mainCurrency, 'EUR');
    expect(await t.runAsync(ledger.runtime.settingsStore.setupDone), isTrue);
  });

  testWidgets('Help search finds hidden module articles and opens an article at 360 dp, font 1.3', (t) async {
    _compactPhone(t);
    final nav = OrbitNavigator((_, settings) {
      final name = settings.name!;
      return name == HelpHomeScreen.route ? const HelpHomeScreen() : HelpArticleScreen(id: name.split('/').last);
    });
    await t.pumpWidget(
      ModuleScope(state: ModuleState.fromSetting('capture:off'), child: _shellHost(nav, HelpHomeScreen.route)),
    );
    final search = find.byType(TextField);
    await _waitFor(t, search);
    expect(find.byKey(const ValueKey('help.capture-setup')), findsNothing);
    await expectMeetsOrbitGuidelines(t);

    await t.enterText(search, 'capture');
    final capture = find.byKey(const ValueKey('help.capture-setup'));
    await _waitFor(t, capture);
    expect(find.text('Turned off in Features'), findsWidgets);

    await t.enterText(search, 'first expense');
    final expense = find.byKey(const ValueKey('help.getting-started-expense'));
    await _waitFor(t, expense);
    final highlighted = t.widget<Text>(
      find.descendant(
        of: expense,
        matching: find.byWidgetPredicate((w) => w is Text && w.semanticsLabel == 'Your first expense'),
      ),
    );
    final spans = (highlighted.textSpan as TextSpan).children!.cast<TextSpan>();
    expect(spans.map((s) => s.text), ['Your ', 'first', ' ', 'expense']);
    expect(spans.where((s) => s.style?.fontWeight == FontWeight.w700).map((s) => s.text), ['first', 'expense']);
    await t.tap(expense);
    await t.pumpAndSettle();
    await _waitFor(t, find.text('What you need first'));
    expect(nav.current, 'help/getting-started-expense');
    expect(find.byKey(const ValueKey('need.account')), findsOneWidget);
    await expectMeetsOrbitGuidelines(t);
  });

  testWidgets('feature switches show state, report changes and meet guidelines at 360 dp, font 1.3', (t) async {
    _compactPhone(t);
    final changes = <(OrbitModule, bool)>[];
    await t.pumpWidget(
      designHost(
        Scaffold(
          body: ListView(
            children: [
              FeatureToggles(
                state: ModuleState.fromSetting('capture:on'),
                focus: OrbitModule.agents,
                onChanged: (m, on) => changes.add((m, on)),
              ),
            ],
          ),
        ),
        textScale: 1.3,
      ),
    );
    expect(find.text('Agents'), findsOneWidget);
    expect(
      t.getTopLeft(find.text('Agents')).dy,
      lessThan(t.getTopLeft(find.text('Investments')).dy),
      reason: 'the module a gate came from is listed first',
    );
    final capture = t.widget<Switch>(
      find.descendant(of: find.byKey(const ValueKey('module.capture')), matching: find.byType(Switch)),
    );
    expect(capture.value, isTrue);
    await t.tap(find.text('Investments'));
    expect(changes, [(OrbitModule.investments, true)]);
    await expectMeetsOrbitGuidelines(t);
  });

  testWidgets('PrereqBanner lists what is missing in order, Create on the first only', (t) async {
    _compactPhone(t);
    final missing = PrereqRules.missing(OrbitFeature.addExpense, PrereqFacts(ledger: LedgerView(loaded: true)));
    await t.pumpWidget(designHost(Scaffold(body: PrereqBanner(missing: missing)), textScale: 1.3));
    expect(find.text('Before you start'), findsOneWidget);
    expect(find.text('You need an account first.'), findsOneWidget);
    expect(find.text('You need an expense category first.'), findsOneWidget);
    expect(find.text('Add account'), findsOneWidget);
    expect(find.text('Add category'), findsNothing);
    await expectMeetsOrbitGuidelines(t);
    await t.pumpWidget(designHost(const Scaffold(body: PrereqBanner(missing: []))));
    expect(find.text('Before you start'), findsNothing);
  });

  testWidgets('number format choice offers both groupings', (t) async {
    String? picked;
    await t.pumpWidget(
      designHost(
        Scaffold(
          body: NumberFormatChoice(value: 'thousands', onChanged: (v) => picked = v),
        ),
      ),
    );
    await t.tap(find.text('12,34,567.00'));
    expect(picked, 'indian');
  });

  testWidgets('Help blocks render headings, numbered steps and links', (t) async {
    final blocks = HelpParser.parseBody(['## Steps', '1. Open [Features](orbit:settings/features).', '2. Done.']);
    await t.pumpWidget(
      designHost(
        Scaffold(
          body: Column(children: [for (final b in blocks) HelpBlockView(block: b)]),
        ),
      ),
    );
    expect(find.text('Steps'), findsOneWidget);
    expect(find.text('1.'), findsOneWidget);
    expect(find.textContaining('Features', findRichText: true), findsOneWidget);
  });
}
