import 'dart:async';

// 0.6 F4 people/link "Merge people": you choose which records are one person. Synthetic people only.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/app/route_table.dart';
import 'package:orbit/core/database/orbit_dao.dart';
import 'package:orbit/features/shared_money/data/sources/sources_guard.dart';
import 'package:orbit/features/shared_money/data/sources/sources_module.dart';
import 'package:orbit/features/shared_money/domain/sources/sources_model.dart';
import 'package:orbit/features/shared_money/domain/sources/sources_read_model.dart';
import 'package:orbit/features/shared_money/presentation/sources/sources_ui.dart';
import 'package:orbit/shared/ledger/data/ledger_store.dart';
import 'package:orbit/shared/ledger/domain/models.dart';

import '../../more/more_test_host.dart';

const bank = Account(id: 'bank', name: 'Bank', groupId: 'g', currency: 'INR', hidden: false, sortOrder: 0);
const sw = Account(id: 'sw', name: 'Splitwise account', groupId: 'g', currency: 'INR', hidden: false, sortOrder: 1);
const food = Category(id: 'food', name: 'Food', type: TxType.expense, parentId: null, sortOrder: 0, archived: false);
const friend = Counterparty(id: 'p7', name: 'Friend A', externalId: 'user:7');
const loanFriend = Counterparty(id: 'l1', name: 'A (loans)');
const other = Counterparty(id: 'l2', name: 'Friend B', externalId: 'user:8');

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
    String push = 'people/link',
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
      accounts: const [bank, sw],
      categories: const [food],
      seed: () => host.db.transaction(
        () => SourcesStore(host.db).put(
          SourcesSnapshot(
            bindings: [if (bound) const SourceBinding(kind: SourceKind.splitwise, accountId: 'sw')],
            counterparties: const [friend, loanFriend, other],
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

  Finder field(String label) => find.byWidgetPredicate((w) => w is TextField && w.decoration?.labelText == label);

  testWidgets('merge two people into one; nothing in the ledger changes', (t) async {
    await boot(t);
    await t.enterText(field('Name for this person'), 'Friend A');
    await t.pump();
    await tap(t, 'Friend A · Splitwise');
    await tap(t, 'A (loans)');
    await tap(t, 'Merge 2 people');
    final s = await stored(t);
    expect(s.counterparties.map((c) => c.id).toSet(), {'p7', 'l2'});
    expect(s.counterparty('p7')!.name, 'Friend A');
    expect(await txs(t), isEmpty);
    expect(find.text('People merged'), findsOneWidget);
    await close(t);
  });

  testWidgets('two Splitwise people are refused and nothing is saved', (t) async {
    await boot(t);
    await t.enterText(field('Name for this person'), 'Mixed');
    await t.pump();
    await tap(t, 'Friend A · Splitwise');
    await tap(t, 'Friend B · Splitwise');
    await tap(t, 'Merge 2 people');
    expect(find.textContaining('Two Splitwise people cannot be merged.'), findsOneWidget);
    expect((await stored(t)).counterparties, hasLength(3));
    await close(t);
  });
}
