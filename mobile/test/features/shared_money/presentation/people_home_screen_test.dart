// 0.6 F4 People screens (PLAN §6, §10 tests 21–23) through the app's real routes, synthetic data only.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/app/route_table.dart';
import 'package:orbit/core/database/orbit_dao.dart';
import 'package:orbit/core/design_system/design_system.dart' hide PartyKind;
import 'package:orbit/core/theme/theme.dart' show orbitTheme;
import 'package:orbit/core/utils/dates.dart';
import 'package:orbit/features/shared_money/data/shared_store.dart';
import 'package:orbit/features/shared_money/data/sources/sources_guard.dart';
import 'package:orbit/features/shared_money/data/sources/sources_module.dart';
import 'package:orbit/features/shared_money/domain/shared_model.dart';
import 'package:orbit/features/shared_money/domain/shared_read_model.dart';
import 'package:orbit/features/shared_money/domain/sources/sources_engine.dart';
import 'package:orbit/features/shared_money/domain/sources/sources_model.dart';
import 'package:orbit/features/shared_money/domain/sources/sources_read_model.dart';
import 'package:orbit/features/shared_money/domain/sources/split_engine.dart';
import 'package:orbit/features/shared_money/presentation/people_home_screen.dart' show PeopleView;
import 'package:orbit/features/shared_money/presentation/record_shared_money_screen.dart' show RecordSharedMoneyScreen;
import 'package:orbit/features/shared_money/presentation/sources/sources_ui.dart';
import 'package:orbit/features/transactions/transactions.dart' show AmountPad;
import 'package:orbit/shared/ledger/data/ledger_store.dart';
import 'package:orbit/shared/ledger/domain/models.dart';

import '../../../support/orbit_guidelines.dart';
import '../../more/more_test_host.dart';

const bank = Account(id: 'bank', name: 'Bank', groupId: 'g', currency: 'INR', hidden: false, sortOrder: 0);
const _sk = 'sk';
const sharedAccount = Account(
  id: _sk,
  name: 'Splitkaro',
  groupId: 'g',
  currency: 'INR',
  hidden: false,
  sortOrder: 1,
);
const food = Category(id: 'food', name: 'Food', type: TxType.expense, parentId: null, sortOrder: 0, archived: false);
const asha = Counterparty(id: 'asha', name: 'Friend A');
const ravi = Counterparty(id: 'ravi', name: 'Friend B');
const flat = Counterparty(id: 'flat', source: SourceKind.splitkaro, name: 'Flat', group: true);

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

  Future<void> boot(
    WidgetTester t, {
    String route = 'people',
    Future<void> Function()? seed,
    List<Tx> txs = const [],
    List<Account> accounts = const [bank, sharedAccount],
    ThemeData? theme,
  }) async {
    await host.boot(
      t,
      route: 'more',
      theme: theme,
      testRoutes: {
        for (final pattern in RouteTable.patterns.where((p) => p.startsWith('people') || p == 'personal-spending'))
          pattern: (context, route) {
            final actual = RouteTable.match(RouteSettings(name: route.name))!;
            return actual.$1(context, actual.$2);
          },
      },
      withShared: true,
      accounts: accounts,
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
    // Centre it, so the pinned Review bar never covers the target.
    await Scrollable.ensureVisible(t.element(finder.last), alignment: 0.5);
    await t.pump();
    await t.tap(finder.last);
    await settle(t);
  }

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

  /// Opens the selector row [headline] and picks [option] in its sheet.
  Future<void> row(WidgetTester t, String headline, String option) async {
    await tap(t, headline);
    await t.pumpAndSettle();
    await t.tap(find.text(option).last);
    await settle(t);
  }

  /// The split's people as (name, ticked), in display order.
  List<(String?, bool?)> splitPeople(WidgetTester t) => [
    for (final e in find.byWidgetPredicate((w) => w is Text && '${w.key}'.contains('split-name-')).evaluate())
      (
        (e.widget as Text).data,
        t
            .widget<Checkbox>(
              find.descendant(
                of: find.ancestor(of: find.byWidget(e.widget), matching: find.byType(InkWell)).first,
                matching: find.byType(Checkbox),
              ),
            )
            .value,
      ),
  ];

  Future<SourcesSnapshot> stored(WidgetTester t) async => (await t.runAsync(() => SourcesStore(host.db).snapshot()))!;
  Future<OrbitData> ledger(WidgetTester t) async => (await t.runAsync(() => OrbitDao(host.db).snapshot()))!;

  /// Splitkaro bound to its account, Friend A and B in group Flat, and a bill (not a group bill, so each person
  /// owes you) where you paid 900.00 split equally by three.
  Future<void> seedFlat({bool withBill = true}) async {
    const base = SourcesSnapshot(
      bindings: [SourceBinding(kind: SourceKind.splitkaro, accountId: _sk)],
      counterparties: [asha, ravi, flat],
      members: [
        GroupMember(groupId: 'flat', counterpartyId: 'asha'),
        GroupMember(groupId: 'flat', counterpartyId: 'ravi'),
      ],
    );
    if (!withBill) return host.db.transaction(() => SourcesStore(host.db).put(base));
    final (bill, split) = SourcesEngine.splitBill(
      id: 'b1',
      source: SourceKind.splitkaro,
      title: 'Groceries',
      date: LocalDate.today().epochDay,
      currency: 'INR',
      total: 90000,
      method: SplitMethod.equal,
      participants: const [(null, 1), ('asha', 1), ('ravi', 1)],
      categoryId: 'food',
      bankAccountId: 'bank',
    );
    final at = LocalDate.today().startOfDayEpochMs;
    final txs = [
      Tx(
        id: 'e1',
        type: TxType.transfer,
        date: at,
        accountId: 'bank',
        toAccountId: _sk,
        amount: 90000,
        toAmount: 90000,
        note: 'Groceries',
        createdAt: 1,
        updatedAt: 1,
      ),
      Tx(
        id: 'e2',
        type: TxType.expense,
        date: at,
        accountId: _sk,
        amount: 30000,
        categoryId: 'food',
        note: 'Groceries',
        createdAt: 1,
        updatedAt: 1,
      ),
    ];
    await host.db.transaction(() async {
      final dao = OrbitDao(host.db);
      for (final t in txs) {
        await dao.upsertTx(t);
      }
      await SourcesStore(host.db).put(
        base.copyWith(
          bills: [bill],
          roles: const [
            RoleLink(txId: 'e1', billId: 'b1', role: EntryRole.paidTransfer),
            RoleLink(txId: 'e2', billId: 'b1', role: EntryRole.ownShare),
          ],
          splits: [split],
        ),
      );
    });
  }

  testWidgets('empty People: centred title, People | Groups, one sentence and one action; no organisation', (t) async {
    await boot(t, accounts: const [bank]);
    expect(find.text('People'), findsWidgets);
    expect(find.text('Groups'), findsOneWidget);
    // §18.3 H: no shared account yet, so the one action creates one (Add account with type Shared).
    expect(find.text('Create a shared account first'), findsOneWidget);
    expect(find.text('Create a shared account'), findsOneWidget);
    expect(find.text('Record shared money'), findsOneWidget);
    for (final gone in ['Organisation', 'organisation', 'Kind', 'P', 'OR', 'Orbit', 'With friends']) {
      expect(find.text(gone), findsNothing, reason: gone);
    }
    // The title sits in the centre of the header.
    final header = t.getRect(find.byType(OrbitHeader));
    final title = t.getCenter(find.descendant(of: find.byType(OrbitHeader), matching: find.text('People')));
    expect((title.dx - header.center.dx).abs(), lessThan(1));
    expect(find.text('Older records'), findsNothing); // no 0.3 records
    await expectMeetsOrbitGuidelines(t);
    await tap(t, 'Create a shared account');
    expect(host.nav.current, 'accountEdit/new?kind=shared');
    await close(t);
  });

  testWidgets('a shared account with nothing yet shows the person empty state, not the account one', (t) async {
    await boot(
      t,
      seed: () => host.db.transaction(
        () => SourcesStore(host.db).put(
          const SourcesSnapshot(
            bindings: [SourceBinding(kind: SourceKind.splitkaro, accountId: _sk)],
          ),
        ),
      ),
    );
    expect(find.text('Create a shared account first'), findsNothing);
    expect(find.text('Track money you share with friends.'), findsOneWidget);
    expect(find.text('Add a person'), findsOneWidget);
    await close(t);
  });

  testWidgets('People and Groups rows show the app, groups and owes-you words; the person page settles up', (t) async {
    await boot(t, seed: seedFlat);
    expect(find.text('Owed to you'), findsOneWidget);
    expect(find.text('Friend A'), findsOneWidget);
    expect(find.text('Flat'), findsNWidgets(2)); // their groups
    expect(find.text('owes you'), findsNWidgets(2));
    Future<void> segment(String label) async {
      await t.tap(find.descendant(of: find.byType(OrbitSegmentedControl<PeopleView>), matching: find.text(label)));
      await settle(t);
    }

    await segment('Groups');
    expect(find.text('Flat'), findsOneWidget);
    expect(find.text('2 people · Splitkaro'), findsOneWidget);
    await segment('People');
    await tap(t, 'Friend A');
    expect(find.text('Settle up'), findsOneWidget);
    expect(find.text('Groceries'), findsOneWidget);
    await tap(t, 'Settle up');
    expect(t.widget<ChoiceChip>(find.widgetWithText(ChoiceChip, 'Settle')).selected, isTrue);
    expect(find.text('owes you'), findsOneWidget);
    expect(find.text('₹300.00'), findsWidgets); // balance shown with the amount, never as a code
    expect(amountShown(t), '₹300.00'); // pre-filled with the full balance
    // More than the balance warns that it flips (D9) but is allowed.
    await typeAmount(t, '400');
    expect(find.text('This is more than the balance, so the balance flips.'), findsOneWidget);
    await typeAmount(t, '300');
    await tap(t, 'Received into');
    await t.pumpAndSettle();
    await t.tap(find.text('Bank').last);
    await settle(t);
    await tap(t, 'Review');
    await tap(t, 'Save');
    final s = await stored(t);
    final settlement = s.bills.singleWhere((b) => b.kind == BillKind.money);
    expect([settlement.owed, settlement.paid, settlement.counterpartyId], [30000, 0, 'asha']);
    final data = await ledger(t);
    final moneyIn = data.txs.singleWhere((x) => x.id != 'e1' && x.id != 'e2');
    expect(
      [moneyIn.type, moneyIn.accountId, moneyIn.toAccountId],
      [TxType.transfer, _sk, 'bank'],
    );
    expect(data.txs.where((x) => x.type == TxType.expense).single.amount, 30000); // spending unchanged
    await close(t);
  });

  testWidgets('add a person: a name only, no account made; duplicate names offer Use existing or Add anyway', (
    t,
  ) async {
    await boot(t, route: 'people/new/person', accounts: const [bank]);
    expect(find.text('New person'), findsWidgets);
    expect(find.text('Kind'), findsNothing);
    await t.enterText(find.byType(TextField), 'Friend A');
    await tap(t, 'Save');
    final s = await stored(t);
    expect(s.counterparties.single.name, 'Friend A');
    expect(s.counterparties.single.source, isNull, reason: 'people are global');
    expect((await ledger(t)).accounts.map((a) => a.id), ['bank']);
    await t.pump(const Duration(seconds: 5)); // let the "Added" snackbar leave the Save button
    await t.pumpAndSettle();
    unawaited(host.nav.push<void>('people/new/person'));
    await settle(t);
    await t.enterText(find.byType(TextField), ' friend a ');
    await tap(t, 'Save');
    expect(find.text(SharedMoneyActions.duplicateName), findsOneWidget);
    expect(find.text('Use existing'), findsOneWidget);
    await tap(t, 'Add anyway');
    expect((await stored(t)).counterparties, hasLength(2));
    await close(t);
  });

  testWidgets('new group picks members; Split a bill from the group pre-ticks them', (t) async {
    await boot(t, route: 'people/new/group', seed: () => seedFlat(withBill: false));
    await t.enterText(find.byType(TextField), 'Trip');
    await tap(t, 'Friend A');
    await tap(t, 'Save');
    final s = await stored(t);
    final trip = s.counterparties.singleWhere((c) => c.name == 'Trip');
    expect(trip.group, isTrue);
    expect(s.membersOf(trip.id).map((c) => c.id), ['asha']);
    unawaited(host.nav.push<void>('people/record?group=${trip.id}'));
    await settle(t);
    expect(splitPeople(t), [('You', true), ('Friend A', true)]);
    await close(t);
  });

  testWidgets('Older records appears in the menu only when 0.3 records exist', (t) async {
    await boot(
      t,
      seed: () => host.db.transaction(
        () => SharedStore(host.db).put(
          const SharedSnapshot(
            parties: [SharedParty(id: 'p', name: 'Colleague', kind: PartyKind.person)],
          ),
        ),
      ),
    );
    await t.tap(find.byTooltip('More actions'));
    await t.pumpAndSettle();
    expect(find.text('Older records'), findsOneWidget);
    expect(find.text('Personal spending'), findsOneWidget);
    expect(find.text('Shared accounts'), findsOneWidget);
    await close(t);
  });

  testWidgets('Record shared money at 360 dp and font 1.3 lays out without clipping amounts', (t) async {
    t.view.physicalSize = const Size(360, 780);
    t.view.devicePixelRatio = 1;
    t.platformDispatcher.textScaleFactorTestValue = 1.3;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
    await boot(t, route: 'people/record?group=flat', seed: seedFlat);
    await typeAmount(t, '1234567.89');
    expect(t.takeException(), isNull);
    for (final m in [SplitMethod.exact, SplitMethod.percent, SplitMethod.shares]) {
      await tap(t, switch (m) {
        SplitMethod.exact => 'Exact',
        SplitMethod.percent => '%',
        _ => 'Shares',
      });
      expect(t.takeException(), isNull, reason: m.code);
    }
    unawaited(host.nav.push<void>('people'));
    await settle(t);
    expect(t.takeException(), isNull);
    await close(t);
  });

  testWidgets('after Save the flow closes back to People with Undo, and Back is never swallowed', (t) async {
    await boot(t, seed: seedFlat);
    unawaited(host.nav.push<void>('people/record?mode=settle&person=asha'));
    await settle(t);
    await tap(t, 'Received into');
    await t.pumpAndSettle();
    await t.tap(find.text('Bank').last);
    await settle(t);
    await tap(t, 'Review');
    await tap(t, 'Save');
    expect(find.byType(RecordSharedMoneyScreen), findsNothing); // the filled form is gone: no double save
    expect(host.nav.current, 'people');
    expect(find.text('Undo'), findsOneWidget);
    expect((await stored(t)).bills.where((b) => b.kind == BillKind.money), hasLength(1));
    // A later visit starts empty and system Back leaves it.
    unawaited(host.nav.push<void>('people/record'));
    await settle(t);
    expect(find.byType(RecordSharedMoneyScreen), findsOneWidget);
    await host.nav.key.currentState!.maybePop();
    await settle(t);
    expect(find.byType(RecordSharedMoneyScreen), findsNothing);
    await close(t);
  });

  testWidgets('someone else paid: the only other person is pre-selected; a missing field says so beside it', (
    t,
  ) async {
    await boot(t, route: 'people/record?person=asha', seed: () => seedFlat(withBill: false));
    await typeAmount(t, '600');
    await tap(t, 'Someone else');
    final payer = t.widget<OrbitListRow>(
      find.descendant(of: find.byType(OrbitSection), matching: find.widgetWithText(OrbitListRow, 'Friend A')).last,
    );
    expect(payer.selected, isTrue);
    // No category yet: the message sits next to Category and nothing is saved.
    await tap(t, 'Review');
    expect(find.byType(ReviewScreen), findsNothing);
    final message = find.text('Choose a category for your share.');
    expect(message, findsOneWidget);
    final category = find.ancestor(of: find.text('Category'), matching: find.byType(OrbitSection));
    expect(find.descendant(of: category, matching: message), findsOneWidget);
    expect(t.getRect(message).top, greaterThanOrEqualTo(0)); // scrolled into view
    await tap(t, 'Category');
    await t.pumpAndSettle();
    await t.tap(find.text('Food').last);
    await settle(t);
    expect(message, findsNothing); // goes away once filled in
    await tap(t, 'Review');
    await tap(t, 'Save');
    final bill = (await stored(t)).bills.single;
    expect([bill.paid, bill.owed, bill.counterpartyId], [0, 30000, 'asha']);
    final data = await ledger(t);
    expect(data.txs.single.amount, 30000); // only my share, as an expense on the shared account
    expect(data.txs.single.accountId, _sk);
    await close(t);
  });

  testWidgets('the amount opens Record expense\'s pad: one "Amount" header, its keys, Done closes it (§17.3)', (
    t,
  ) async {
    await boot(t, route: 'people/record?group=flat', seed: () => seedFlat(withBill: false));
    await t.tap(find.byKey(const ValueKey('amount-hero')));
    await t.pumpAndSettle();
    expect(find.byType(AmountPad), findsOneWidget);
    expect(find.byType(AmountKeypad), findsNothing);
    expect(find.text('Amount'), findsOneWidget, reason: 'the title is not repeated');
    final pad = find.byType(AmountPad);
    for (final key in ['1', '2', '3', '4', '5', '6', '7', '8', '9', '0', '00', '.', 'Done']) {
      expect(
        find.descendant(of: pad, matching: find.text(key)),
        findsOneWidget,
        reason: key,
      );
    }
    expect(find.descendant(of: pad, matching: find.byIcon(Icons.calculate_outlined)), findsOneWidget);
    expect(
      find.descendant(of: pad, matching: find.byTooltip('Currencies')),
      findsNothing,
      reason: 'one currency',
    );
    for (final k in ['4', '2', '5']) {
      await t.tap(find.descendant(of: pad, matching: find.text(k)));
      await t.pump();
    }
    await t.tap(find.descendant(of: pad, matching: find.text('Done')));
    await settle(t);
    expect(find.byType(AmountPad), findsNothing);
    expect(amountShown(t), '₹425.00');
    // Reopening keeps the amount pristine (ORB-009): the first digit replaces it.
    await t.tap(find.byKey(const ValueKey('amount-hero')));
    await t.pumpAndSettle();
    await t.tap(find.descendant(of: find.byType(AmountPad), matching: find.text('9')));
    await t.pump();
    await t.tap(find.descendant(of: find.byType(AmountPad), matching: find.byTooltip('Close')));
    await settle(t);
    expect(find.byType(AmountPad), findsNothing);
    expect(amountShown(t), '₹9.00');
    await close(t);
  });

  // ------------------------------------------------------------------ design overhaul step 2b (§3.4, 3.5, 3.7, 3.8)

  const longName = 'Alexandra Kulkarni-Rao X'; // 24 characters
  Future<void> seedLong() => host.db.transaction(
    () => SourcesStore(host.db).put(
      const SourcesSnapshot(
        bindings: [SourceBinding(kind: SourceKind.splitkaro, accountId: _sk)],
        counterparties: [
          Counterparty(id: 'long', name: longName),
          ravi,
          flat,
        ],
        members: [
          GroupMember(groupId: 'flat', counterpartyId: 'long'),
          GroupMember(groupId: 'flat', counterpartyId: 'ravi'),
        ],
      ),
    ),
  );

  testWidgets('split rows at 360 dp and 1.3: a 24-character name stays on one line in Exact, % and Shares', (t) async {
    t.view.physicalSize = const Size(360, 780);
    t.view.devicePixelRatio = 1;
    t.platformDispatcher.textScaleFactorTestValue = 1.3;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
    await boot(t, route: 'people/record?group=flat', seed: seedLong);
    await typeAmount(t, '1200');
    final name = find.byKey(const ValueKey('split-name-long'));
    // Equal: the share sits on the right, the name still has one line.
    expect(t.widget<Text>(name).data, longName);
    expect(find.byKey(const ValueKey('split-share-long')), findsOneWidget);
    for (final m in [SplitMethod.exact, SplitMethod.percent, SplitMethod.shares]) {
      await tap(t, switch (m) {
        SplitMethod.exact => 'Exact',
        SplitMethod.percent => '%',
        _ => 'Shares',
      });
      expect(t.takeException(), isNull, reason: m.code);
      await t.ensureVisible(name);
      await t.pump();
      final text = t.widget<Text>(name);
      expect([text.maxLines, text.overflow, text.softWrap], [1, TextOverflow.ellipsis, false], reason: m.code);
      const lineHeight = 19 * 1.3;
      expect(t.getSize(name).height, lessThan(lineHeight * 1.5), reason: '${m.code}: one line');
      expect(t.getSize(name).width, greaterThan(100), reason: '${m.code}: the name gets the free width');
      final input = find.byKey(ValueKey('input-long-${m.code}'));
      expect(input, findsOneWidget, reason: m.code);
      final box = t.getRect(input);
      expect(box.width, 88);
      expect(box.right, lessThanOrEqualTo(360));
      if (m == SplitMethod.percent) {
        for (final (who, v) in [('null', '50'), ('long', '25'), ('ravi', '25')]) {
          await t.enterText(find.byKey(ValueKey('input-$who-percent')), v);
        }
        await t.pump();
      }
      final share = find.byKey(const ValueKey('split-share-long'));
      if (m == SplitMethod.exact) {
        expect(share, findsNothing, reason: 'Exact: the input is the share');
      } else {
        expect(share, findsOneWidget, reason: '${m.code}: computed share under the name');
        expect(t.getRect(share).top, greaterThan(t.getRect(name).top));
        expect(t.widget<Text>(share).data, m == SplitMethod.percent ? '₹300.00' : '₹400.00');
      }
    }
    expect(t.takeException(), isNull);
    await close(t);
  });

  testWidgets('pickers, the date dialog and the keypad never bring the keyboard back to Title', (t) async {
    // Tall enough that the whole form stays built: Title must keep its state between pickers.
    t.view.physicalSize = const Size(400, 1600);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    await boot(t, route: 'people/record?group=flat', seed: () => seedFlat(withBill: false));
    final title = find.byKey(const ValueKey('title-field'));
    expect(t.testTextInput.isVisible, isFalse, reason: 'Title is not autofocused');
    Future<void> focusTitle() async {
      await t.ensureVisible(title);
      await t.tap(title);
      await t.pump();
      expect(t.testTextInput.isVisible, isTrue);
    }

    void noKeyboard(String after) {
      expect(t.testTextInput.isVisible, isFalse, reason: after);
      final editable = t.widget<EditableText>(find.descendant(of: title, matching: find.byType(EditableText)));
      expect(editable.focusNode.hasFocus, isFalse, reason: after);
    }

    await focusTitle();
    await tap(t, 'Flat'); // With: the party picker
    await t.pumpAndSettle();
    await t.tap(find.widgetWithText(ChoiceChip, 'Groups'));
    await t.pumpAndSettle();
    await t.tap(find.text('Flat').last);
    await settle(t);
    noKeyboard('With');

    await focusTitle();
    await row(t, 'Category', 'Food');
    noKeyboard('Category');

    await focusTitle();
    await row(t, 'From', 'Bank');
    noKeyboard('From');

    await focusTitle();
    await tap(t, 'Date');
    await t.pumpAndSettle();
    await t.tap(find.text('Cancel'));
    await settle(t);
    noKeyboard('Date');

    await focusTitle();
    await typeAmount(t, '900');
    noKeyboard('Amount keypad');
    expect(amountShown(t), '₹900.00');
    await close(t);
  });

  double contrast(Color a, Color b) {
    final x = a.computeLuminance(), y = b.computeLuminance();
    return ((x > y ? x : y) + 0.05) / ((x > y ? y : x) + 0.05);
  }

  for (final brightness in Brightness.values) {
    testWidgets('Record shared money text meets 4.5:1 in the ${brightness.name} theme', (t) async {
      final theme = orbitTheme(brightness: brightness);
      final scheme = theme.colorScheme;
      await boot(t, route: 'people/record?group=flat', seed: () => seedFlat(withBill: false), theme: theme);
      Color colorOf(Finder f) => t.widget<Text>(f).style!.color!;
      void readable(String what, Color c, Color on) =>
          expect(contrast(c, on), greaterThanOrEqualTo(4.5), reason: '$what in ${brightness.name}');
      final hero = find.descendant(of: find.byKey(const ValueKey('amount-hero')), matching: find.byType(Text));
      readable('empty amount', colorOf(hero), scheme.surface);
      await typeAmount(t, '900');
      expect(colorOf(hero), scheme.onSurface);
      readable('amount', colorOf(hero), scheme.surface);
      final title = t.widget<TextField>(find.byKey(const ValueKey('title-field')));
      readable('Title hint', title.decoration!.hintStyle!.color!, scheme.surface);
      readable('Title text', title.style!.color!, scheme.surface);
      readable('name', colorOf(find.byKey(const ValueKey('split-name-asha'))), scheme.surface);
      readable('equal share', colorOf(find.byKey(const ValueKey('split-share-asha'))), scheme.surface);
      await tap(t, 'Shares');
      readable('computed share', colorOf(find.byKey(const ValueKey('split-share-asha'))), scheme.surface);
      final field = t.widget<TextField>(
        find.descendant(of: find.byKey(const ValueKey('input-asha-shares')), matching: find.byType(TextField)),
      );
      final fill = field.decoration!.fillColor!;
      readable('input', field.style!.color!, fill);
      readable('input hint', field.decoration!.hintStyle!.color!, fill);
      readable('input suffix', field.decoration!.suffixStyle!.color!, fill);
      await close(t);
    });
  }
}
