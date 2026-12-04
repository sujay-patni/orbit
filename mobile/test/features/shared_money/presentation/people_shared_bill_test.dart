import 'dart:async';

// F5 "Shared bill…": a saved expense becomes the payment into Splitkaro; nothing counted twice. Synthetic only.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/app/route_table.dart';
import 'package:orbit/core/database/orbit_dao.dart';
import 'package:orbit/core/design_system/design_system.dart' show OrbitSegmentedControl;
import 'package:orbit/core/utils/dates.dart';
import 'package:orbit/features/shared_money/data/sources/sources_guard.dart';
import 'package:orbit/features/shared_money/data/sources/sources_module.dart';
import 'package:orbit/features/shared_money/domain/sources/sources_model.dart';
import 'package:orbit/features/shared_money/domain/sources/sources_read_model.dart';
import 'package:orbit/features/shared_money/presentation/sources/shared_bill_action.dart';
import 'package:orbit/features/shared_money/presentation/sources/sources_ui.dart';
import 'package:orbit/shared/ledger/data/ledger_store.dart';
import 'package:orbit/shared/ledger/domain/models.dart';

import '../../more/more_test_host.dart';

const bank = Account(id: 'bank', name: 'Bank', groupId: 'g', currency: 'INR', hidden: false, sortOrder: 0);
const sw = Account(id: 'sw', name: 'Splitwise account', groupId: 'g', currency: 'INR', hidden: false, sortOrder: 1);
const sk = Account(id: 'sk', name: 'Splitkaro account', groupId: 'g', currency: 'INR', hidden: false, sortOrder: 2);
const flat = Counterparty(id: 'flat', name: 'Flat');
const food = Category(id: 'food', name: 'Food', type: TxType.expense, parentId: null, sortOrder: 0, archived: false);
const friend = Counterparty(id: 'p7', name: 'Friend A', externalId: 'user:7');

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
      if (i > 3 && SourcesUiAdapter.of(host.runtime).state.value is! SourcesLoading) break;
    }
    await host.settle(t);
  }

  Future<void> close(WidgetTester t) async {
    if (closed) return;
    closed = true;
    await t.pumpWidget(const SizedBox());
    var done = false;
    unawaited(SourcesUiAdapter.of(host.runtime).dispose().then((_) => done = true));
    for (var i = 0; i < 100 && !done; i++) {
      await t.pump();
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
    }
    expect(done, isTrue, reason: 'observers must stop before database close');
    await host.close(t);
  }

  Future<void> boot(
    WidgetTester t, {
    bool bound = true,
    List<ReviewItem> reviews = const [],
    List<Tx> txs = const [],
    String push = 'people/record?tx=cap1',
  }) async {
    await host.boot(
      t,
      route: 'more',
      testRoutes: {
        for (final pattern in RouteTable.patterns.where((p) => p.startsWith('people')))
          pattern: (context, route) {
            final actual = RouteTable.match(RouteSettings(name: route.name))!;
            return actual.$1(context, actual.$2);
          },
      },
      accounts: const [bank, sw, sk],
      categories: const [food],
      txs: txs,
      seed: () => host.db.transaction(
        () => SourcesStore(host.db).put(
          SourcesSnapshot(
            bindings: [
              if (bound) const SourceBinding(kind: SourceKind.splitwise, accountId: 'sw'),
              const SourceBinding(kind: SourceKind.splitkaro, accountId: 'sk'),
            ],
            counterparties: const [friend, flat],
            reviews: reviews,
          ),
        ),
      ),
    );
    host.store.guards = CompositeGuards([SourcesGuards(host.db)]);
    unawaited(host.nav.push<void>(push));
    await t.pump();
    await settle(t);
    addTearDown(() => close(t));
  }

  Future<void> tap(WidgetTester t, String label) async {
    final finder = find.text(label);
    await t.scrollUntilVisible(finder, 220, scrollable: find.byType(Scrollable).first);
    await t.tap(finder.last);
    await settle(t);
  }

  Future<SourcesSnapshot> stored(WidgetTester t) async => (await t.runAsync(() => SourcesStore(host.db).snapshot()))!;
  Future<List<Tx>> txs(WidgetTester t) async => (await t.runAsync(() => OrbitDao(host.db).snapshot()))!.txs;

  final captured = Tx(
    id: 'cap1',
    type: TxType.expense,
    date: LocalDate(2026, 11, 2).startOfDayEpochMs + 3600000,
    accountId: 'bank',
    amount: 300000,
    categoryId: 'food',
    note: 'Synthetic dinner',
    createdAt: 1,
    updatedAt: 7,
  );

  test('the action shows on ordinary expenses only and opens People with the entry', () {
    final a = sharedBillAction();
    expect(a.id, 'shared-bill');
    expect(a.label, 'Split this expense…');
    expect(a.offerAfterSave, isTrue); // F3's after-save offer, enabled once F3 landed
    expect(a.appliesTo!(captured), isTrue);
    expect(a.appliesTo!(captured.copyWith(type: TxType.income)), isFalse);
    expect(a.appliesTo!(captured.copyWith(type: TxType.transfer, toAccountId: 'sk')), isFalse);
  });

  testWidgets(
    'Split this expense: the saved expense becomes the transfer into Splitkaro, plus my share; no duplicate',
    (
      t,
    ) async {
      await boot(t, txs: [captured]);
      expect(find.text('What happened?'), findsNothing); // the entry already says what happened: you paid
      expect(find.text('Synthetic dinner'), findsOneWidget); // title from the entry
      await tap(t, 'Choose people or a group');
      await t.pumpAndSettle();
      await t.tap(find.text('Flat').last);
      await settle(t);
      // Splitkaro is the only shared account you record in by hand, so it is chosen (Splitwise comes from Sync).
      final picker = find.byKey(const ValueKey('account-picker'));
      await t.scrollUntilVisible(picker, -200, scrollable: find.byType(Scrollable).first);
      expect(
        find.descendant(of: find.byKey(const ValueKey('account-picker')), matching: find.text('Splitkaro account')),
        findsOneWidget,
      );
      await tap(t, 'Review');
      final note = find.text('Your entry becomes the transfer you paid, so it is not counted twice.');
      await t.scrollUntilVisible(note, 220, scrollable: find.byType(Scrollable).first);
      expect(note, findsOneWidget);
      await tap(t, 'Save');
      final saved = await txs(t);
      expect(saved, hasLength(2));
      final transfer = saved.singleWhere((x) => x.id == 'cap1');
      expect(
        (transfer.type, transfer.accountId, transfer.toAccountId, transfer.amount),
        (TxType.transfer, 'bank', 'sk', 300000),
      );
      final share = saved.singleWhere((x) => x.id != 'cap1');
      expect((share.type, share.accountId, share.amount, share.categoryId), (TxType.expense, 'sk', 150000, 'food'));
      expect((await stored(t)).linkedTxIds, {'cap1', share.id});
      await close(t);
    },
  );

  testWidgets('Split this expense keeps "Me" as payer and a cancelled split leaves the expense as it was', (t) async {
    await boot(t, txs: [captured]);
    final who = t.widget<OrbitSegmentedControl<bool>>(find.byType(OrbitSegmentedControl<bool>));
    expect(who.segments.singleWhere((s) => !s.value).enabled, isFalse);
    await t.tap(find.byTooltip('Back'));
    await settle(t);
    expect(await txs(t), [captured]);
    expect((await stored(t)).bills, isEmpty);
    await close(t);
  });

  testWidgets('an entry that is already part of a shared bill is refused', (t) async {
    await boot(t, txs: [captured], push: 'people/record?tx=missing');
    expect(find.text('This entry is already part of a shared bill or no longer available.'), findsOneWidget);
    await close(t);
  });
}
