import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/app/route_table.dart';
import 'package:orbit/core/database/orbit_dao.dart';
import 'package:orbit/core/design_system/design_system.dart' show OrbitSegmentedControl;
import 'package:orbit/core/utils/dates.dart';
import 'package:orbit/features/shared_money/data/shared_store.dart';
import 'package:orbit/features/shared_money/data/sources/sources_guard.dart';
import 'package:orbit/features/shared_money/data/sources/sources_module.dart';
import 'package:orbit/features/shared_money/domain/shared_commands.dart';
import 'package:orbit/features/shared_money/domain/shared_model.dart';
import 'package:orbit/features/shared_money/domain/shared_read_model.dart';
import 'package:orbit/features/shared_money/domain/sources/sources_model.dart';
import 'package:orbit/features/shared_money/domain/sources/sources_read_model.dart';
import 'package:orbit/features/shared_money/presentation/people_home_screen.dart' show PeopleView;
import 'package:orbit/features/shared_money/presentation/sources/sources_ui.dart';
import 'package:orbit/features/transactions/transactions.dart' show AmountPad;
import 'package:orbit/shared/ledger/data/ledger_store.dart';
import 'package:orbit/shared/ledger/domain/models.dart';

import '../../more/more_test_host.dart';

const bank = Account(id: 'bank', name: 'Bank', groupId: 'g', currency: 'INR', hidden: false, sortOrder: 0);
const sk = Account(id: 'sk', name: 'Splitkaro account', groupId: 'g', currency: 'INR', hidden: false, sortOrder: 1);
const loan = Account(id: 'loan', name: 'Borrow account', groupId: 'g', currency: 'INR', hidden: false, sortOrder: 2);
const food = Category(id: 'food', name: 'Food', type: TxType.expense, parentId: null, sortOrder: 0, archived: false);
const friend = Counterparty(id: 'loan-person', name: 'Friend A');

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
      if (i > 3 && sources is! SourcesLoading && !sharedLoading && find.text('Saving…').evaluate().isEmpty) {
        break;
      }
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
    expect(done, isTrue, reason: 'observers must stop before database close');
    await host.close(t);
  }

  Future<void> boot(
    WidgetTester t, {
    String route = 'people',
    bool hidden = false,
    Future<void> Function()? seed,
    List<Tx> txs = const [],
  }) async {
    await host.boot(
      t,
      route: 'more',
      hidden: hidden,
      testRoutes: {
        for (final pattern in RouteTable.patterns.where((p) => p.startsWith('people')))
          pattern: (context, route) {
            final actual = RouteTable.match(RouteSettings(name: route.name))!;
            return actual.$1(context, actual.$2);
          },
      },
      withShared: true,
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

  Future<void> tap(WidgetTester t, String label) async {
    final finder = find.text(label);
    await t.scrollUntilVisible(finder, 220, scrollable: find.byType(Scrollable).first);
    await Scrollable.ensureVisible(t.element(finder.last), alignment: 0.5);
    await t.pump();
    await t.tap(finder.last);
    await settle(t);
  }

  Finder field(String label) => find.byWidgetPredicate(
    (w) => w is TextField && (w.decoration?.labelText == label || w.decoration?.hintText == label),
  );
  Future<void> enter(WidgetTester t, String label, String value) async {
    await t.scrollUntilVisible(field(label), 200, scrollable: find.byType(Scrollable).first);
    await t.enterText(field(label), value);
    await t.pump();
  }

  Future<SourcesSnapshot> stored(WidgetTester t) async => (await t.runAsync(() => SourcesStore(host.db).snapshot()))!;
  Future<OrbitData> ledger(WidgetTester t) async => (await t.runAsync(() => OrbitDao(host.db).snapshot()))!;

  const asha = Counterparty(id: 'asha', name: 'Friend A');
  const ravi = Counterparty(id: 'ravi', name: 'Friend B');
  const meera = Counterparty(id: 'meera', name: 'Friend C');
  const flat = Counterparty(id: 'flat', source: SourceKind.splitkaro, name: 'Flat', group: true);
  Future<void> seedFlat() => host.db.transaction(
    () => SourcesStore(host.db).put(
      const SourcesSnapshot(
        bindings: [
          SourceBinding(kind: SourceKind.splitkaro, accountId: 'sk'),
          SourceBinding(kind: SourceKind.borrow, accountId: 'loan'),
        ],
        counterparties: [asha, ravi, meera, flat, friend],
        members: [
          GroupMember(groupId: 'flat', counterpartyId: 'asha'),
          GroupMember(groupId: 'flat', counterpartyId: 'ravi'),
          GroupMember(groupId: 'flat', counterpartyId: 'meera'),
        ],
      ),
    ),
  );

  /// Types [value] on the Record expense amount pad (opened from the hero amount) and closes it with Done.
  Future<void> typeAmount(WidgetTester t, String value) async {
    final field = find.byKey(const ValueKey('amount-hero'));
    await t.scrollUntilVisible(field, -200, scrollable: find.byType(Scrollable).first);
    await t.tap(field);
    await t.pumpAndSettle();
    for (final k in value.split('')) {
      await t.tap(find.descendant(of: find.byType(AmountPad), matching: find.text(k)).last);
      await t.pump();
    }
    await t.tap(find.descendant(of: find.byType(AmountPad), matching: find.text('Done')).last);
    await settle(t);
  }

  /// The amount the form holds, as the hero shows it.
  String amountShown(WidgetTester t) =>
      t.widget<Text>(find.descendant(of: find.byKey(const ValueKey('amount-hero')), matching: find.byType(Text))).data!;
  Future<void> row(WidgetTester t, String headline, String option) async {
    await tap(t, headline);
    await t.pumpAndSettle();
    await t.tap(find.text(option).last);
    await settle(t);
  }

  testWidgets(
    'Split a bill with a group, one member left out: What happened first, review, one atomic save, People list',
    (t) async {
      await boot(t, route: 'people/record?group=flat', seed: seedFlat);
      expect(find.text('What happened?'), findsOneWidget);
      expect(t.widget<ChoiceChip>(find.widgetWithText(ChoiceChip, 'Split')).selected, isTrue);
      // The group's shared account is chosen for you, shown in the same selector row as "Paid from" (§18.13).
      expect(
        find.descendant(of: find.byKey(const ValueKey('account-picker')), matching: find.text('Splitkaro account')),
        findsOneWidget,
      );
      await typeAmount(t, '3000');
      await enter(t, 'Title', 'Flat dinner');
      // The group pre-ticks You and its three members; leave one out.
      await tap(t, 'Friend C');
      await row(t, 'From', 'Bank');
      await row(t, 'Category', 'Food');
      await tap(t, 'Review');
      expect(find.text('Shares'), findsOneWidget);
      expect(find.text('Transfer Bank → Splitkaro account'), findsOneWidget);
      expect(find.text('Your share, expense from Splitkaro account'), findsOneWidget);
      await tap(t, 'Save');
      final records = await stored(t), data = await ledger(t);
      expect(records.bills, hasLength(1));
      final split = records.splitOf(records.bills.single.id)!;
      expect(
        [for (final p in split.participants) (p.who, p.share)],
        [(null, 100000), ('asha', 100000), ('ravi', 100000)],
      );
      expect(split.groupId, 'flat');
      expect(data.txs.where((tx) => tx.type == TxType.transfer).single.amount, 300000);
      final share = data.txs.where((tx) => tx.type == TxType.expense).single;
      expect([share.amount, share.accountId, share.categoryId], [100000, 'sk', 'food']);
      unawaited(host.nav.push<void>('people'));
      await settle(t);
      expect(find.text('Friend B'), findsOneWidget);
      // A group bill is between you and the group (§18.11 item 3): people stay settled, Flat owes you.
      expect(find.text('owes you'), findsNothing);
      expect(find.text('settled'), findsNWidgets(4));
      await t.tap(find.descendant(of: find.byType(OrbitSegmentedControl<PeopleView>), matching: find.text('Groups')));
      await settle(t);
      expect(find.text('Flat'), findsOneWidget);
      expect(find.text('owes you'), findsOneWidget);
      await close(t);
    },
  );

  testWidgets('a restore during the form refuses the save and keeps the typed amount', (t) async {
    await boot(t, route: 'people/record?mode=lent&person=loan-person', seed: seedFlat);
    expect(t.widget<ChoiceChip>(find.widgetWithText(ChoiceChip, 'Lent')).selected, isTrue);
    await typeAmount(t, '5000');
    // Two shared accounts and a person (people are global): the account is chosen first, in F1's account picker.
    await row(t, 'Shared account', 'Borrow account');
    await row(t, 'Paid from', 'Bank');
    final before = await ledger(t);
    await t.runAsync(() async {
      await host.runtime.boundary.mutate(() => OrbitDao(host.db).replaceAll(before));
      host.runtime.datasetGeneration.value++;
    });
    await settle(t);
    await tap(t, 'Review');
    await tap(t, 'Save');
    expect(find.textContaining(LedgerStore.replacedMessage), findsWidgets);
    expect(amountShown(t), '₹5,000.00');
    expect((await stored(t)).bills, isEmpty);
    expect((await ledger(t)).txs, before.txs);
    await close(t);
  });

  testWidgets(
    'legacy query opens Orbit unchanged, source query opens stored source bill, colliding IDs are unavailable',
    (t) async {
      final at = LocalDate.today().startOfDayEpochMs;
      final old = Tx(
        id: 'old',
        type: TxType.expense,
        date: at,
        accountId: 'bank',
        amount: 10000,
        categoryId: 'food',
        createdAt: 1,
        updatedAt: 1,
      );
      final own = old.copyWith(id: 'source-own', accountId: 'sk');
      final legacy = SharedCommands.attachBill(
        const SharedSnapshot(
          parties: [SharedParty(id: 'p', name: 'Colleague', kind: PartyKind.person)],
        ),
        old,
        'INR',
        'Legacy dinner',
        const {'p': 4000},
        6000,
      ).snapshot;
      final id = legacy.items.single.id;
      final sourceBill = SourceBill(
        id: 'source-bill',
        source: SourceKind.splitkaro,
        externalId: 'source-bill',
        kind: BillKind.bill,
        counterpartyId: null,
        title: 'Source dinner',
        date: LocalDate.today().epochDay,
        currency: 'INR',
        total: 10000,
        paid: 0,
        owed: 10000,
        revision: 1,
        categoryId: 'food',
      );
      await boot(
        t,
        route: 'people?item=${Uri.encodeQueryComponent(id)}',
        txs: [old, own],
        seed: () => host.db.transaction(() async {
          await SharedStore(host.db).put(legacy);
          await SourcesStore(host.db).put(
            SourcesSnapshot(
              bindings: const [SourceBinding(kind: SourceKind.splitkaro, accountId: 'sk')],
              bills: [sourceBill],
              roles: const [RoleLink(txId: 'source-own', billId: 'source-bill', role: EntryRole.ownShare)],
            ),
          );
        }),
      );
      expect(find.text('Legacy dinner'), findsWidgets); // opened read-only in Older records
      expect(find.text('Edit title / note'), findsNothing);
      unawaited(host.nav.push<void>('people?item=source-bill'));
      await settle(t);
      expect(find.text('Source dinner'), findsOneWidget);
      expect(find.text('Your share'), findsOneWidget);
      // A real ID collision between independent record namespaces must never select an arbitrary owner.
      await t.runAsync(
        () => host.runtime.boundary.mutate(
          () => host.db.transaction(
            () => SharedStore(host.db).put(
              legacy.copyWith(
                items: [
                  SharedItem(
                    id: 'source-bill',
                    title: 'Legacy dinner',
                    kind: SharedKind.bill,
                    date: old.date,
                    currency: 'INR',
                    total: 10000,
                    ownShare: 6000,
                    sourceTxId: old.id,
                    categoryId: 'food',
                  ),
                ],
                debts: [
                  for (final d in legacy.debts)
                    SharedDebt(
                      id: d.id,
                      itemId: 'source-bill',
                      partyId: d.partyId,
                      direction: d.direction,
                      principal: d.principal,
                    ),
                ],
              ),
            ),
          ),
        ),
      );
      await settle(t);
      expect(find.textContaining('This shared link is ambiguous'), findsOneWidget);
      for (final path in ['people', 'people/source/borrow', 'people/counterparty/x', 'people/record', 'people/older']) {
        final spec = RouteTable.specOf(path);
        expect(spec.bar, isFalse);
        expect(spec.tab, 'more');
      }
      await close(t);
    },
  );
}
