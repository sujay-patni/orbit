import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/core/design_system/display/orbit_list_row.dart';
import 'package:orbit/core/design_system/layout/orbit_scaffold.dart';
import 'package:orbit/core/preferences/settings.dart';
import 'package:orbit/core/theme/theme.dart';
import 'package:orbit/shared/ledger/domain/models.dart';

import '../../../support/orbit_guidelines.dart';
import '../../more/more_test_host.dart';

void main() {
  late MoreTestHost host;
  setUp(() => host = MoreTestHost());

  testWidgets(
    'Settings keeps tabs and Back, shows currencies and empty deleted accounts with privacy hidden',
    (t) async {
      await host.boot(t, hidden: true);
      expect(find.text('Settings'), findsWidgets);
      expect(find.text('Money'), findsOneWidget);
      await host.tapRow(t, 'Deleted accounts');
      expect(find.text('No deleted accounts'), findsOneWidget);
      await t.tap(find.byTooltip('Close'));
      await host.settle(t);
      await t.scrollUntilVisible(
        find.text('Main currency'),
        250,
        scrollable: find.byType(Scrollable).first,
      );
      await t.pumpAndSettle();
      expect(find.text('INR (₹)'), findsOneWidget);
      await t.scrollUntilVisible(
        find.text('Other currencies'),
        100,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('\$'), findsOneWidget);
      await t.tap(find.byTooltip('Back'));
      await host.settle(t);
      expect(host.nav.current, 'more');
      expect(find.byTooltip('Show amounts'), findsOneWidget);
      await host.close(t);
    },
  );

  testWidgets('Settings management rows open their registered routes', (
    t,
  ) async {
    await host.boot(t);
    for (final pair in const [
      ('Account groups', 'groups'),
      ('Order and visibility', 'accountsSetting'),
      ('Income categories', 'categories/income'),
      ('Expense categories', 'categories/expense'),
      ('Budgets', 'budgets'),
      ('Tags', 'tags'),
      ('Repeating entries', 'repeats'),
      ('Other currencies', 'currencies'),
    ]) {
      await t.drag(find.byType(Scrollable).first, const Offset(0, 3000));
      await host.settle(t);
      await host.tapRow(t, pair.$1);
      expect(host.nav.current, pair.$2);
      host.nav.key.currentState!.pop();
      await host.settle(t);
    }
    await host.close(t);
  });

  testWidgets(
    'direct toggles write preferences and rebuild the current values',
    (t) async {
      await host.boot(t);
      await host.tapRow(t, 'Subcategories');
      expect(host.store.state.settings.subcategories, isFalse);
      await t.drag(find.byType(Scrollable).first, const Offset(0, 3000));
      await host.settle(t);
      await host.tapRow(t, 'Swipe changes period');
      expect(host.store.state.settings.swipeChangesPeriod, isFalse);
      await host.tapRow(t, 'Show notes in lists');
      expect(host.store.state.settings.showDescription, isFalse);
      await host.tapRow(t, 'Suggest from past entries');
      expect(host.store.state.settings.autocomplete, isFalse);
      final saved = await t.runAsync(host.runtime.settingsStore.load);
      expect(saved, host.store.state.settings);
      await host.close(t);
    },
  );

  testWidgets(
    'choice dialogs select, persist, mark current option and dismiss without changing on Close',
    (t) async {
      await host.boot(t);
      await host.tapRow(t, 'Card spending');
      expect(find.byIcon(Icons.check), findsOneWidget);
      await t.tap(find.text('When you pay the bill').last);
      await host.settle(t);
      expect(host.store.state.settings.cardDisplay, Settings.cardLumpSum);
      await t.drag(find.byType(Scrollable).first, const Offset(0, 3000));
      await host.settle(t);
      await host.tapRow(t, 'Open app on');
      await t.tap(find.text('Calendar').last);
      await host.settle(t);
      expect(host.store.state.settings.startInCalendar, isTrue);
      await host.tapRow(t, 'Week starts on');
      await t.tap(find.text('Sunday'));
      await host.settle(t);
      expect(host.store.state.settings.weekStart, DateTime.sunday);
      await host.tapRow(t, 'Carry over balance');

      expect(host.store.state.settings.carryOver, isTrue);
      await host.tapRow(t, 'Start with');
      await t.tap(find.text('Amount').last);
      await host.settle(t);
      expect(host.store.state.settings.inputFromAmount, isTrue);
      await host.tapRow(t, 'Start with');
      await t.tap(find.byTooltip('Close'));
      await host.settle(t);
      expect(host.store.state.settings.inputFromAmount, isTrue);
      expect(
        await t.runAsync(host.runtime.settingsStore.load),
        host.store.state.settings,
      );
      await host.close(t);
    },
  );

  testWidgets(
    'monthly start filters input, clamps to 1–31, saves weekend rule and cancels safely',
    (t) async {
      await host.boot(t);
      await host.tapRow(t, 'Month starts on');
      await t.enterText(find.byType(TextField), 'a999');
      expect(
        t.widget<TextField>(find.byType(TextField)).controller!.text,
        '99',
      );
      await t.tap(find.textContaining('Following Monday'));
      await t.tap(find.text('Save'));
      await host.settle(t);
      expect(host.store.state.settings.monthStartDay, 31);
      expect(
        host.store.state.settings.monthStartWeekend,
        Settings.weekendNextMonday,
      );
      await host.tapRow(t, 'Month starts on');
      await t.enterText(find.byType(TextField), '');
      await t.tap(find.byTooltip('Close'));
      await host.settle(t);
      expect(host.store.state.settings.monthStartDay, 31);
      await host.tapRow(t, 'Month starts on');
      await t.enterText(find.byType(TextField), '00');
      await t.tap(find.text('Save'));
      await host.settle(t);
      expect(host.store.state.settings.monthStartDay, 1);
      await host.close(t);
    },
  );

  testWidgets('retired stubs stay absent and main currency is read-only', (t) async {
    t.view.physicalSize = const Size(360, 780);
    t.view.devicePixelRatio = 1;
    t.platformDispatcher.textScaleFactorTestValue = 1.3;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
    await host.boot(t);
    for (final label in ['Deleted account group', 'Income-Expenses Color Setting', 'Time Input']) {
      expect(find.text(label), findsNothing);
    }
    expect(find.text('Main currency'), findsOneWidget);
    await t.tap(find.text('Main currency'));
    await host.settle(t);
    expect(find.byType(AlertDialog), findsNothing);
    final semantics = t.ensureSemantics();
    try {
      await expectMeetsOrbitGuidelines(t);
    } finally {
      semantics.dispose();
    }
    expect(host.store.state.settings, const Settings());
    await host.close(t);
  });

  testWidgets(
    'deleted account restore and transfer-expense checkbox persist and refresh while dialog remains open',
    (t) async {
      await host.boot(
        t,
        groups: const [
          AccountGroup(
            id: 'bank',
            name: 'Bank',
            kind: GroupKind.bank,
            sortOrder: 0,
          ),
          AccountGroup(
            id: 'save',
            name: 'Savings',
            kind: GroupKind.savings,
            sortOrder: 1,
          ),
        ],
        accounts: const [
          Account(
            id: 'bank',
            name: 'Regular bank',
            groupId: 'bank',
            currency: 'INR',
            hidden: false,
            sortOrder: 0,
          ),
          Account(
            id: 'save',
            name: 'Synthetic savings',
            groupId: 'save',
            currency: 'INR',
            hidden: true,
            sortOrder: 1,
          ),
          Account(
            id: 'old',
            name: 'Deleted savings',
            groupId: 'save',
            currency: 'INR',
            hidden: false,
            sortOrder: 2,
            deleted: true,
          ),
        ],
      );
      await host.tapRow(t, 'Count transfers as spending');
      expect(find.text('Regular bank'), findsNothing);
      expect(find.text('Deleted savings'), findsNothing);
      expect(find.text('Synthetic savings'), findsOneWidget);
      await t.tap(find.descendant(of: find.byType(BottomSheet), matching: find.byType(Switch)));
      await host.settle(t);
      expect(
        t.widget<Switch>(find.descendant(of: find.byType(BottomSheet), matching: find.byType(Switch))).value,
        isTrue,
      );
      expect(
        host.store.state.accounts.firstWhere((a) => a.id == 'save').transferAsExpense,
        isTrue,
      );
      await t.tap(find.byTooltip('Close'));
      await host.settle(t);
      await t.drag(find.byType(Scrollable).first, const Offset(0, 3000));
      await host.settle(t);
      await host.tapRow(t, 'Deleted accounts');
      expect(find.text('Deleted savings'), findsOneWidget);
      await t.tap(find.text('Restore'));
      await host.settle(t);
      expect(find.text('No deleted accounts'), findsOneWidget);
      expect(
        host.store.state.accounts.firstWhere((a) => a.id == 'old').deleted,
        isFalse,
      );
      final snapshot = await t.runAsync(host.store.dao.snapshot);
      final rows = snapshot!.accounts;
      expect(rows.firstWhere((a) => a.id == 'old').deleted, isFalse);
      expect(rows.firstWhere((a) => a.id == 'save').transferAsExpense, isTrue);
      await host.close(t);
    },
  );

  for (final brightness in Brightness.values) {
    testWidgets('Settings starts at screenTop and ends trailing values at the row edge (${brightness.name})', (
      t,
    ) async {
      t.view.physicalSize = const Size(1080, 2400);
      t.view.devicePixelRatio = 3;
      t.platformDispatcher.textScaleFactorTestValue = 1.3;
      addTearDown(t.view.reset);
      addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
      await host.boot(t, theme: orbitTheme(brightness: brightness));
      final bar = t.getRect(find.byType(OrbitHeader).first);
      expect(t.getRect(find.text('General')).top - bar.bottom, moreOrLessEquals(OrbitSpacing.screenTop, epsilon: 2));
      final row = t.getRect(find.ancestor(of: find.text('Main currency'), matching: find.byType(OrbitListRow)));
      final value = t.getRect(find.text('INR (₹)'));
      expect(value.right, moreOrLessEquals(row.right - OrbitSpacing.gutter, epsilon: 1));
      expect(value.left, greaterThan(row.center.dx));
      expect(t.takeException(), isNull);
      await host.close(t);
    });
  }
}
