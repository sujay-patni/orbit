import 'dart:async';

// F5 people/splitwise: save key + Sync now with a fake transport and fake cipher (no network, no real key).
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/app/route_table.dart';
import 'package:orbit/core/database/orbit_dao.dart';
import 'package:orbit/core/preferences/key_value_store.dart';
import 'package:orbit/core/utils/dates.dart';
import 'package:orbit/features/shared_money/data/sources/sources_guard.dart';
import 'package:orbit/features/shared_money/data/sources/sources_module.dart';
import 'package:orbit/features/shared_money/data/sources/splitwise_client.dart';
import 'package:orbit/features/shared_money/data/sources/splitwise_sync.dart';
import 'package:orbit/features/shared_money/domain/sources/sources_model.dart';
import 'package:orbit/features/shared_money/domain/sources/sources_read_model.dart';
import 'package:orbit/features/shared_money/presentation/sources/sources_ui.dart';
import 'package:orbit/shared/ledger/data/ledger_store.dart';
import 'package:orbit/shared/ledger/domain/models.dart';

import '../../more/more_test_host.dart';
import '../splitwise_fake.dart';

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
  late FakeSplitwise fake;
  late MemoryKeyValueStore prefs;
  var closed = false;
  setUp(() {
    host = MoreTestHost();
    fake = FakeSplitwise(expenses: [fakeExpense('11'), fakeExpense('12', iPaid: true)]);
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
    String push = 'people/splitwise',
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
            counterparties: const [friend],
            reviews: reviews,
          ),
        ),
      ),
    );
    host.store.guards = CompositeGuards([SourcesGuards(host.db)]);
    SplitwiseSync.install(
      host.runtime,
      SplitwiseSync(keys: SplitwiseKeyStore(prefs, FakeCipher()), client: SplitwiseClient(fake)),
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

  Future<SourcesSnapshot> stored(WidgetTester t) async => (await t.runAsync(() => SourcesStore(host.db).snapshot()))!;
  Future<List<Tx>> txs(WidgetTester t) async => (await t.runAsync(() => OrbitDao(host.db).snapshot()))!.txs;

  Finder keyField() => find.byWidgetPredicate((w) => w is TextField && w.obscureText);

  testWidgets('save key, Sync now: changes wait in review, ledger untouched, key never in clear', (t) async {
    await boot(t);
    expect(find.text('No key saved.'), findsOneWidget);
    await t.enterText(keyField(), fakeKey);
    await tap(t, 'Save key');
    expect(find.text('A key is saved.'), findsOneWidget);
    expect(prefs.values.values.whereType<String>().any((v) => v.contains(fakeKey)), isFalse);
    expect(find.text(fakeKey), findsNothing);
    await tap(t, 'Sync now');
    expect(find.text('2 changes to review.'), findsOneWidget);
    expect(fake.keys.toSet(), {fakeKey});
    expect((await stored(t)).reviews, hasLength(2));
    expect(await txs(t), isEmpty);
    await tap(t, 'Review changes (2)');
    expect(host.nav.current, 'people/review');
    await close(t);
  });

  testWidgets('a refused key shows the reason and records nothing', (t) async {
    await boot(t);
    await t.enterText(keyField(), fakeKey);
    await tap(t, 'Save key');
    fake.status = 401;
    await tap(t, 'Sync now');
    expect(find.text(SplitwiseFetchError.keyRefused.message), findsOneWidget);
    expect((await stored(t)).reviews, isEmpty);
    await close(t);
  });

  testWidgets('no Splitwise account: Sync now is off and nothing is fetched', (t) async {
    await boot(t, bound: false);
    await t.enterText(keyField(), fakeKey);
    await tap(t, 'Save key');
    final button = t.widget<FilledButton>(find.widgetWithText(FilledButton, 'Sync now'));
    expect(button.onPressed, isNull);
    expect(fake.calls, isEmpty);
    await close(t);
  });
}
