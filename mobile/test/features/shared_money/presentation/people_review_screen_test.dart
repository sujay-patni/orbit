import 'dart:async';

// F5 Splitwise review list screen: synthetic review items only (no network, no real account).
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/app/route_table.dart';
import 'package:orbit/core/database/orbit_dao.dart';
import 'package:orbit/core/design_system/states.dart';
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

  Future<void> boot(WidgetTester t, {bool bound = true, List<ReviewItem> reviews = const []}) async {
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
            counterparties: const [friend],
            reviews: reviews,
          ),
        ),
      ),
    );
    host.store.guards = CompositeGuards([SourcesGuards(host.db)]);
    unawaited(host.nav.push<void>('people/review'));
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
  Map<String, ReviewState> states(SourcesSnapshot s) => {for (final r in s.reviews) r.incoming.externalId: r.state};

  testWidgets('no Splitwise account: review offers setup and writes nothing', (t) async {
    await boot(t, bound: false, reviews: [item('e1')]);
    expect(find.text('Choose the Splitwise account first'), findsOneWidget);
    await t.tap(find.text('Set up Splitwise'));
    await settle(t);
    expect(host.nav.current, 'people/source/splitwise');
    expect(await txs(t), isEmpty);
    await close(t);
  });

  testWidgets('apply the simple ones: dry run first, nothing written until confirmed; bank items stay open', (t) async {
    await boot(t, reviews: [item('e1'), item('e2', owed: 30000), item('e3', paid: 240000)]);
    expect(find.text('3 open changes'), findsOneWidget);
    await pick(t, 'Category for the simple ones', 'Food');
    await tap(t, 'Apply the simple ones (2)');
    expect(find.text('All 2 simple changes can be saved.'), findsOneWidget);
    expect(await txs(t), isEmpty, reason: 'the preview is a dry run');
    expect(states(await stored(t)).values, everyElement(ReviewState.open));
    await tap(t, 'Apply 2');
    expect((await txs(t)).map((x) => x.amount).toSet(), {60000, 30000});
    expect((await txs(t)).map((x) => x.categoryId).toSet(), {'food'});
    expect(states(await stored(t)), {'e1': ReviewState.accepted, 'e2': ReviewState.accepted, 'e3': ReviewState.open});
    expect(find.text('1 open change'), findsOneWidget);
    expect(find.textContaining('Apply the simple ones'), findsNothing);
    await close(t);
  });

  testWidgets('accept an I-paid item needs the paying account; then saves transfer and share together', (t) async {
    await boot(t, reviews: [item('e3', paid: 240000)]);
    await tap(t, 'Accept');
    await tap(t, 'Save');
    expect(find.byType(RefusedNotice), findsOneWidget);
    expect(await txs(t), isEmpty);
    expect(states(await stored(t)), {'e3': ReviewState.open});
    await pick(t, 'Paid or received account', 'Bank (INR)');
    await pick(t, 'Category', 'Food');
    await tap(t, 'Save');
    final saved = await txs(t);
    expect(saved.where((x) => x.type == TxType.transfer).single.amount, 240000);
    expect(saved.where((x) => x.type == TxType.expense).single.categoryId, 'food');
    expect(states(await stored(t)), {'e3': ReviewState.accepted});
    expect(find.text('Nothing to review'), findsOneWidget);
    await close(t);
  });

  testWidgets('skip is undoable and never touches the ledger', (t) async {
    await boot(t, reviews: [item('e1')]);
    await tap(t, 'Skip');
    expect(states(await stored(t)), {'e1': ReviewState.skipped});
    expect(find.text('Nothing to review'), findsOneWidget);
    await t.tap(find.text('Undo'));
    await settle(t);
    expect(states(await stored(t)), {'e1': ReviewState.open});
    expect(find.text('1 open change'), findsOneWidget);
    expect(await txs(t), isEmpty);
    await close(t);
  });
}
