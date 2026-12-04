import 'dart:async';

// F5 people/cutover + before-cutover matching in review: synthetic data, fake Splitwise total (no network).
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/app/route_table.dart';
import 'package:orbit/core/database/orbit_dao.dart';
import 'package:orbit/core/design_system/states.dart';
import 'package:orbit/core/preferences/key_value_store.dart';
import 'package:orbit/core/utils/dates.dart';
import 'package:orbit/features/shared_money/data/sources/sources_guard.dart';
import 'package:orbit/features/shared_money/data/sources/sources_module.dart';
import 'package:orbit/features/shared_money/data/sources/splitwise_client.dart';
import 'package:orbit/features/shared_money/data/sources/splitwise_sync.dart';
import 'package:orbit/features/shared_money/domain/sources/sources_model.dart';
import 'package:orbit/features/shared_money/domain/sources/sources_read_model.dart';
import 'package:orbit/features/shared_money/presentation/people_forms.dart';
import 'package:orbit/features/shared_money/presentation/sources/sources_ui.dart';
import 'package:orbit/shared/ledger/data/ledger_store.dart';
import 'package:orbit/shared/ledger/domain/models.dart';

import '../../more/more_test_host.dart';
import '../splitwise_fake.dart';

const bank = Account(id: 'bank', name: 'Bank', groupId: 'g', currency: 'INR', hidden: false, sortOrder: 0);
const sw = Account(id: 'sw', name: 'Splitwise account', groupId: 'g', currency: 'INR', hidden: false, sortOrder: 1);
const food = Category(id: 'food', name: 'Food', type: TxType.expense, parentId: null, sortOrder: 0, archived: false);
const friend = Counterparty(id: 'p7', name: 'Friend A', externalId: 'user:7');

ReviewItem item(String id, {int paid = 0, int owed = 60000, ReviewKind kind = ReviewKind.newBill}) {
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
  return ReviewItem(id: ReviewItem.idFor(b), kind: kind, incoming: b);
}

void main() {
  late MoreTestHost host;
  late MemoryKeyValueStore prefs;
  var closed = false;
  setUp(() {
    host = MoreTestHost();
    prefs = MemoryKeyValueStore();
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
    List<Cutover> cutovers = const [],
    List<Tx> txs = const [],
    List<Recurring> recurring = const [],
    String push = 'people/cutover',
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
      recurring: recurring,
      seed: () => host.db.transaction(
        () => SourcesStore(host.db).put(
          SourcesSnapshot(
            bindings: [if (bound) const SourceBinding(kind: SourceKind.splitwise, accountId: 'sw')],
            counterparties: const [friend],
            reviews: reviews,
            cutovers: cutovers,
          ),
        ),
      ),
    );
    host.store.guards = CompositeGuards([SourcesGuards(host.db)]);
    SplitwiseSync.install(
      host.runtime,
      SplitwiseSync(keys: SplitwiseKeyStore(prefs, FakeCipher()), client: SplitwiseClient(FakeSplitwise())),
    );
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

  final billDay = LocalDate(2026, 11, 2);
  Tx typed(
    String id, {
    String type = TxType.expense,
    int amount = 60000,
    String account = 'sw',
    String? to,
    String? category = 'food',
  }) => Tx(
    id: id,
    type: type,
    date: billDay.startOfDayEpochMs + 3600000,
    accountId: account,
    toAccountId: to,
    amount: amount,
    categoryId: category,
    note: 'Typed $id',
    createdAt: 1,
    updatedAt: 1,
  );
  Finder field(String label) => find.byWidgetPredicate((w) => w is TextField && w.decoration?.labelText == label);

  testWidgets('start date re-sorts open items; balance check shows Splitwise total and difference; repeats listed', (
    t,
  ) async {
    prefs.values.addAll({'total': '-60000', 'total_currency': 'INR'});
    await boot(
      t,
      reviews: [item('e1')],
      recurring: [
        Recurring(
          id: 'r1',
          type: TxType.expense,
          accountId: 'sw',
          amount: 50000,
          note: 'Synthetic rent share',
          frequency: 'monthly',
          nextDate: LocalDate(2030, 1, 1).startOfDayEpochMs,
        ),
      ],
    );
    expect(find.text('No start date yet'), findsOneWidget);
    expect(find.text('Splitwise says'), findsOneWidget);
    expect(find.text('Difference'), findsOneWidget);
    await t.scrollUntilVisible(find.text('Synthetic rent share'), 200, scrollable: find.byType(Scrollable).first);
    expect(find.text('Synthetic rent share'), findsOneWidget);
    await t.scrollUntilVisible(field('Start date (YYYY-MM-DD)'), -200, scrollable: find.byType(Scrollable).first);
    await t.enterText(field('Start date (YYYY-MM-DD)'), '2026-11-10');
    await tap(t, 'Save start date');
    final s = await stored(t);
    expect(s.cutovers.single.date, LocalDate(2026, 11, 10).epochDay);
    expect(s.reviews.single.kind, ReviewKind.beforeCutover);
    expect(find.text('1 before the start date to match'), findsOneWidget);
    expect(await txs(t), isEmpty);
    await close(t);
  });

  testWidgets('matching a before-cutover bill links the typed entries and creates none', (t) async {
    await boot(
      t,
      push: 'people/review',
      reviews: [item('e3', paid: 240000, kind: ReviewKind.beforeCutover)],
      cutovers: [Cutover(source: SourceKind.splitwise, date: LocalDate(2026, 11, 10).epochDay)],
      txs: [
        typed('share'),
        typed('pay', type: TxType.transfer, amount: 240000, account: 'bank', to: 'sw', category: null),
      ],
    );
    await tap(t, 'Match');
    await pick(t, 'Your share entry', '2026-11-02 · Typed share');
    await pick(t, 'Payment entry', '2026-11-02 · Typed pay');
    await tap(t, 'Save match');
    expect((await txs(t)).map((x) => x.id).toSet(), {'share', 'pay'});
    final s = await stored(t);
    expect(s.linkedTxIds, {'share', 'pay'});
    expect(s.reviews.single.state, ReviewState.accepted);
    expect(s.bills.single.categoryId, 'food');
    await close(t);
  });

  testWidgets('no typed entry: matching says so and only skip remains useful', (t) async {
    await boot(
      t,
      push: 'people/review',
      reviews: [item('e1', kind: ReviewKind.beforeCutover)],
    );
    await tap(t, 'Match');
    expect(find.textContaining('No typed your share entry found'), findsOneWidget);
    await tap(t, 'Save match');
    expect(find.byType(RefusedNotice), findsOneWidget);
    expect(await txs(t), isEmpty);
    await close(t);
  });
}
