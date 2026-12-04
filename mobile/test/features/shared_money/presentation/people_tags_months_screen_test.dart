import 'dart:async';

// F5 D5 Unassigned tagging + D6 private month (review and bill page): synthetic data only.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/app/route_table.dart';
import 'package:orbit/core/database/orbit_dao.dart';
import 'package:orbit/core/utils/dates.dart';
import 'package:orbit/features/shared_money/data/sources/sources_guard.dart';
import 'package:orbit/features/shared_money/data/sources/sources_module.dart';
import 'package:orbit/features/shared_money/domain/sources/sources_model.dart';
import 'package:orbit/features/shared_money/domain/sources/sources_read_model.dart';
import 'package:orbit/features/shared_money/presentation/people_forms.dart';
import 'package:orbit/features/shared_money/presentation/sources/sources_ui.dart';
import 'package:orbit/shared/ledger/data/ledger_store.dart';
import 'package:orbit/shared/ledger/domain/models.dart';

import '../../more/more_test_host.dart';

const bank = Account(id: 'bank', name: 'Bank', groupId: 'g', currency: 'INR', hidden: false, sortOrder: 0);
const sw = Account(id: 'sw', name: 'Splitwise account', groupId: 'g', currency: 'INR', hidden: false, sortOrder: 1);
const food = Category(id: 'food', name: 'Food', type: TxType.expense, parentId: null, sortOrder: 0, archived: false);
const friend = Counterparty(id: 'p7', name: 'Friend A', externalId: 'user:7');

ReviewItem item(String id, {int paid = 0, int owed = 60000}) {
  final b = ImportedBill(
    externalId: id,
    remoteVersion: 'v1',
    kind: BillKind.bill,
    title: 'Synthetic $id',
    date: LocalDate(2026, 11, 2).epochDay,
    currency: 'INR',
    total: 240000,
    paid: paid,
    owed: owed,
    counterpartyExternalId: 'user:7',
  );
  return ReviewItem(id: ReviewItem.idFor(b), kind: ReviewKind.newBill, incoming: b);
}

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
    String push = 'people/review',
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
      txs: txs,
      seed: () => host.db.transaction(
        () => SourcesStore(host.db).put(
          SourcesSnapshot(
            bindings: [if (bound) const SourceBinding(kind: SourceKind.splitwise, accountId: 'sw')],
            counterparties: const [friend],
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

  Future<void> pick(WidgetTester t, String label, String value) async {
    final finder = find.byWidgetPredicate((w) => w is PeoplePick<String> && w.label == label);
    await t.scrollUntilVisible(finder, 200, scrollable: find.byType(Scrollable).first);
    await t.tap(find.descendant(of: finder, matching: find.byType(OutlinedButton)).first);
    await t.pumpAndSettle();
    await t.tap(find.text(value).last);
    await settle(t);
  }

  Future<SourcesSnapshot> stored(WidgetTester t) async => (await t.runAsync(() => SourcesStore(host.db).snapshot()))!;
  Future<List<Tx>> txs(WidgetTester t) async => (await t.runAsync(() => OrbitDao(host.db).snapshot()))!.txs;

  Future<void> pickAt(WidgetTester t, String label, int index, String value) async {
    final finder = find.byWidgetPredicate((w) => w is PeoplePick<String> && w.label == label).at(index);
    await t.ensureVisible(finder);
    await t.pump();
    await t.tap(find.descendant(of: finder, matching: find.byType(OutlinedButton)).first);
    await t.pumpAndSettle();
    await t.tap(find.text(value).last);
    await settle(t);
  }

  Tx typed(String id, int amount) => Tx(
    id: id,
    type: TxType.expense,
    date: LocalDate(2026, 10, 20).startOfDayEpochMs + 3600000,
    accountId: 'sw',
    amount: amount,
    categoryId: 'food',
    note: 'Typed $id',
    createdAt: 1,
    updatedAt: 1,
  );

  testWidgets('tag an older Splitwise entry with a person, then clear it; entries never change', (t) async {
    await boot(t, push: 'people/unassigned/splitwise', txs: [typed('old1', 50000), typed('old2', 20000)]);
    expect(find.text('2026-10-20 · Typed old1'), findsOneWidget);
    final before = await txs(t);
    await pickAt(t, 'Person or group', 0, 'Friend A');
    expect((await stored(t)).tags.single, const EntryTag(txId: 'old1', counterpartyId: 'p7'));
    unawaited(host.nav.push<void>('people/counterparty/p7'));
    await settle(t);
    expect(find.text('you owe'), findsNWidgets(2)); // the total and the Splitwise line
    unawaited(host.nav.push<void>('people/unassigned/splitwise'));
    await settle(t);
    await pickAt(t, 'Person or group', 0, 'No one (Unaccounted)');
    expect((await stored(t)).tags, isEmpty);
    expect(await txs(t), before);
    await close(t);
  });

  testWidgets('private month: chosen on accept, changed back on the bill page; Splitwise date kept', (t) async {
    await boot(t, reviews: [item('e1')]);
    await tap(t, 'Accept');
    await pick(t, 'Count my share in', 'Dec 2026');
    await pick(t, 'Category', 'Food');
    await tap(t, 'Save');
    var s = await stored(t);
    final bill = s.bills.single;
    expect((bill.date, bill.privateDate), (LocalDate(2026, 11, 2).epochDay, LocalDate(2026, 12, 1).epochDay));
    final share = (await txs(t)).single;
    expect(LocalDate.fromEpochMs(share.date), LocalDate(2026, 12, 1));
    unawaited(host.nav.push<void>('people?item=${Uri.encodeQueryComponent(bill.id)}'));
    await settle(t);
    expect(find.text('Splitwise date stays 2026-11-02.'), findsOneWidget);
    await pick(t, 'Count my share in', 'Bill month (Nov 2026)');
    s = await stored(t);
    expect(s.bills.single.privateDate, isNull);
    expect(LocalDate.fromEpochMs((await txs(t)).single.date), LocalDate(2026, 11, 2));
    await close(t);
  });
}
