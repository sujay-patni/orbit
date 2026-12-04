// 0.6 F4 PLAN §18.11/§18.13: shared accounts screens through the app's real routes, synthetic data only.
// Unaccounted row and Assign (F3's amount pad, over-assign refused), the person page per shared account with a
// total, the group form's account picker, and every changed screen at 360 dp, text 1.0 and 1.3, light and dark.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/app/route_table.dart';
import 'package:orbit/core/design_system/design_system.dart' hide PartyKind;
import 'package:orbit/core/theme/theme.dart' show orbitTheme;
import 'package:orbit/core/utils/dates.dart';
import 'package:orbit/features/shared_money/data/sources/sources_guard.dart';
import 'package:orbit/features/shared_money/data/sources/sources_module.dart';
import 'package:orbit/features/shared_money/domain/shared_read_model.dart';
import 'package:orbit/features/shared_money/domain/sources/sources_model.dart';
import 'package:orbit/features/shared_money/domain/sources/sources_read_model.dart';
import 'package:orbit/features/shared_money/presentation/sources/sources_ui.dart';
import 'package:orbit/features/transactions/transactions.dart' show AmountPad;
import 'package:orbit/shared/ledger/data/ledger_store.dart';
import 'package:orbit/shared/ledger/domain/models.dart';

import '../../../support/orbit_guidelines.dart';
import '../../more/more_test_host.dart';

const _groups = [
  AccountGroup(id: 'g-bank', name: 'Accounts', kind: GroupKind.bank, sortOrder: 0),
  AccountGroup(id: 'g-shared', name: 'Shared', kind: GroupKind.shared, sortOrder: 1),
];
const bank = Account(id: 'bank', name: 'Bank', groupId: 'g-bank', currency: 'INR', hidden: false, sortOrder: 0);
const sk = Account(id: 'sk', name: 'Splitkaro', groupId: 'g-shared', currency: 'INR', hidden: false, sortOrder: 1);
const loan = Account(id: 'loan', name: 'Borrow', groupId: 'g-shared', currency: 'INR', hidden: false, sortOrder: 2);
const food = Category(id: 'food', name: 'Food', type: TxType.expense, parentId: null, sortOrder: 0, archived: false);

void main() {
  late MoreTestHost host;
  var closed = false;
  setUp(() {
    host = MoreTestHost();
    closed = false;
  });

  Future<void> settle(WidgetTester t) async {
    for (var i = 0; i < 100; i++) {
      await t.pump(const Duration(milliseconds: 20));
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
      final sources = SourcesUiAdapter.of(host.runtime).state.value;
      final sharedLoading =
          host.sharedAdapter?.active == true && host.sharedAdapter!.repository.state.value is SharedLoading;
      if (i > 3 && sources is! SourcesLoading && !sharedLoading && find.text('Saving…').evaluate().isEmpty) break;
    }
    await host.settle(t);
  }

  Future<void> close(WidgetTester t) async {
    if (closed) return;
    closed = true;
    await t.pumpWidget(const SizedBox());
    var done = false;
    unawaited(
      Future.wait([
        SourcesUiAdapter.of(host.runtime).dispose(),
        if (host.sharedAdapter != null) host.sharedAdapter!.dispose(),
      ]).then((_) => done = true),
    );
    for (var i = 0; i < 100 && !done; i++) {
      await t.pump();
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
    }
    await host.close(t);
  }

  final at = LocalDate.today().startOfDayEpochMs;
  Tx entry(String id, String type, String account, int amount, {String? to, String? category}) => Tx(
    id: id,
    type: type,
    date: at,
    accountId: account,
    toAccountId: to,
    amount: amount,
    toAmount: to == null ? null : amount,
    categoryId: category,
    note: id,
    createdAt: 1,
    updatedAt: 1,
  );

  /// Splitkaro: a direct 600.00 expense (Unaccounted −600), 100.00 of it assigned to Friend A. Borrow: 200.00 lent
  /// from Bank, all assigned to Friend A. So Friend A: Splitkaro −100, Borrow +200, total +100.
  final txs = [
    entry('direct', TxType.expense, 'sk', 60000, category: 'food'),
    entry('lent', TxType.transfer, 'bank', 20000, to: 'loan'),
  ];
  final day = LocalDate.today().epochDay;
  Future<void> seed() => host.db.transaction(
    () => SourcesStore(host.db).put(
      SourcesSnapshot(
        bindings: const [
          SourceBinding(kind: SourceKind.splitkaro, accountId: 'sk'),
          SourceBinding(kind: SourceKind.borrow, accountId: 'loan'),
        ],
        counterparties: const [
          Counterparty(id: 'asha', name: 'Friend A'),
          Counterparty(id: 'ravi', name: 'Friend B'),
          Counterparty(id: 'flat', source: SourceKind.splitkaro, name: 'Flat', group: true),
        ],
        members: const [
          GroupMember(groupId: 'flat', counterpartyId: 'asha'),
          GroupMember(groupId: 'flat', counterpartyId: 'ravi'),
        ],
        assignments: [
          Assignment(
            id: 'a1',
            source: SourceKind.splitkaro,
            counterpartyId: 'asha',
            amount: -10000,
            currency: 'INR',
            date: day,
          ),
          Assignment(
            id: 'a2',
            source: SourceKind.borrow,
            counterpartyId: 'asha',
            amount: 20000,
            currency: 'INR',
            date: day,
          ),
        ],
      ),
    ),
  );

  Future<void> boot(WidgetTester t, {String route = 'people', ThemeData? theme}) async {
    await host.boot(
      t,
      route: 'more',
      theme: theme,
      testRoutes: {
        for (final pattern in RouteTable.patterns.where((p) => p.startsWith('people')))
          pattern: (context, route) {
            final actual = RouteTable.match(RouteSettings(name: route.name))!;
            return actual.$1(context, actual.$2);
          },
      },
      withShared: true,
      groups: _groups,
      accounts: const [bank, sk, loan],
      categories: const [food],
      txs: txs,
      seed: seed,
    );
    host.store.guards = CompositeGuards([SourcesGuards(host.db)]);
    unawaited(host.nav.push<void>(route));
    await t.pump();
    await settle(t);
    addTearDown(() => close(t));
  }

  Future<void> open(WidgetTester t, String route) async {
    unawaited(host.nav.push<void>(route));
    await settle(t);
  }

  Future<void> tap(WidgetTester t, Finder finder) async {
    await t.scrollUntilVisible(finder, 220, scrollable: find.byType(Scrollable).first);
    await t.tap(finder.last);
    await settle(t);
  }

  Future<void> typeAmount(WidgetTester t, String value) async {
    await t.tap(find.byKey(const ValueKey('amount-hero')));
    await t.pumpAndSettle();
    for (final k in value.split('')) {
      await t.tap(find.descendant(of: find.byType(AmountPad), matching: find.text(k)).last);
      await t.pump();
    }
    await t.tap(find.descendant(of: find.byType(AmountPad), matching: find.text('Done')).last);
    await settle(t);
  }

  Future<SourcesSnapshot> stored(WidgetTester t) async => (await t.runAsync(() => SourcesStore(host.db).snapshot()))!;

  testWidgets('People shows each account\'s Unaccounted; Assign uses the amount pad and may go negative', (
    t,
  ) async {
    await boot(t);
    final row = find.byKey(const ValueKey('unaccounted-splitkaro'));
    expect(row, findsOneWidget);
    expect(find.descendant(of: row, matching: find.text('Splitkaro · tap to assign')), findsOneWidget);
    expect(find.byKey(const ValueKey('unaccounted-borrow')), findsNothing, reason: 'Borrow is all assigned');
    await tap(t, row);
    expect(host.nav.current, 'people/assign/splitkaro');
    expect(find.text('Assign from Splitkaro'), findsWidgets);
    expect(find.text('You owe others'), findsOneWidget);
    expect(find.text('₹500.00'), findsOneWidget);

    // Missing fields are named beside them; nothing is saved.
    await t.tap(find.text('Assign').last);
    await settle(t);
    expect(find.text('Enter an amount.'), findsOneWidget);
    expect(find.text('Choose a person or group.'), findsOneWidget);

    // §18.14 "Allow, go negative": 600 of an Unaccounted 500 is saved and says what it leaves.
    await typeAmount(t, '600');
    expect(find.text('Unaccounted will be −₹100.00'), findsOneWidget);
    await tap(t, find.byKey(const ValueKey('assign-to')));
    await t.tap(find.text('Friend B').last);
    await settle(t);
    await t.tap(find.text('Assign').last);
    await settle(t);
    final added = (await stored(t)).assignments.singleWhere((a) => a.counterpartyId == 'ravi');
    expect([added.source, added.amount], [SourceKind.splitkaro, -60000]);
    expect(host.nav.current, 'people');
    expect(find.text('Assigned ₹600.00 to Friend B'), findsOneWidget);
    // People now shows the negative Unaccounted the other way (others owe you ₹100).
    expect(
      find.descendant(of: find.byKey(const ValueKey('unaccounted-splitkaro')), matching: find.text('₹100.00')),
      findsOneWidget,
    );
    await close(t);
  });

  testWidgets('a person page shows each shared account on its own line and a total', (t) async {
    await boot(t, route: 'people/counterparty/asha');
    expect(find.text('By shared account'), findsOneWidget);
    expect(find.byKey(const ValueKey('balance-splitkaro-INR')), findsOneWidget);
    expect(find.byKey(const ValueKey('balance-borrow-INR')), findsOneWidget);
    expect(find.text('Total'), findsOneWidget);
    expect(find.text('₹100.00'), findsWidgets);
    await close(t);
  });

  testWidgets('a new group picks its shared account in the account picker', (t) async {
    await boot(t, route: 'people/new/group');
    final picker = find.byKey(const ValueKey('group-account'));
    expect(picker, findsOneWidget);
    await t.enterText(find.byType(TextField).first, 'Trip');
    await tap(t, picker);
    expect(find.byType(OrbitTwoLevelPicker<String>), findsOneWidget);
    await t.tap(find.text('Borrow').last);
    await settle(t);
    await tap(t, find.text('Friend A'));
    await t.tap(find.text('Save').last);
    await settle(t);
    final trip = (await stored(t)).counterparties.singleWhere((c) => c.name == 'Trip');
    expect([trip.group, trip.source], [true, SourceKind.borrow]);
    await close(t);
  });

  // §18.13: every changed screen at 360 dp, text 1.0 and 1.3, light and dark: no overflow, 48 dp labelled targets.
  const screens = [
    'people',
    'people/assign/splitkaro',
    'people/counterparty/asha',
    'people/counterparty/flat',
    'people/record',
    'people/new/group',
    'people/apps',
    'people/source/splitkaro',
    'people/link',
  ];
  for (final brightness in Brightness.values) {
    for (final scale in [1.0, 1.3]) {
      testWidgets('shared accounts screens at 360 dp, text $scale, ${brightness.name}', (t) async {
        t.view.physicalSize = const Size(360, 780);
        t.view.devicePixelRatio = 1;
        t.platformDispatcher.textScaleFactorTestValue = scale;
        addTearDown(t.view.resetPhysicalSize);
        addTearDown(t.view.resetDevicePixelRatio);
        addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
        await boot(t, theme: orbitTheme(brightness: brightness));
        for (final route in screens) {
          await open(t, route);
          expect(t.takeException(), isNull, reason: route);
          await expectLater(t, meetsGuideline(androidTapTargetGuideline), reason: route);
          await expectLater(t, meetsGuideline(labeledTapTargetGuideline), reason: route);
          if (route == 'people/record') {
            for (final mode in ['Split', 'Lent', 'Borrowed', 'Settle']) {
              final label = find.descendant(of: find.byType(ChoiceChip), matching: find.text(mode));
              expect(label.hitTestable(), findsOneWidget, reason: mode);
              expect(t.renderObject<RenderParagraph>(label).didExceedMaxLines, isFalse, reason: mode);
            }
          }
          // Section headers and amounts line up with the page gutter.
          for (final header in find.byType(OrbitSection).evaluate().take(3)) {
            expect(t.getRect(find.byWidget(header.widget)).left, 0, reason: route);
          }
        }
        if (brightness == Brightness.light && scale == 1.0) {
          await open(t, 'people/assign/splitkaro');
          await expectMeetsOrbitGuidelines(t);
        }
        await close(t);
      });
    }
  }
}
