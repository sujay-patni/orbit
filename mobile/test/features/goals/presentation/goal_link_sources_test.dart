import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/core/database/orbit_dao.dart';
import 'package:orbit/features/goals/domain/goal.dart';
import 'package:orbit/features/goals/domain/goal_link_engine.dart';
import 'package:orbit/features/goals/presentation/goal_link_screens.dart';
import 'package:orbit/features/goals/presentation/goals_routes.dart';
import 'package:orbit/shared/ledger/domain/models.dart';

import '../../more/more_test_host.dart';

// Only synthetic ledger data. Real repository/store and real route-state recreation.
const hdfc = Account(
  id: 'hdfc',
  name: 'HDFC',
  groupId: 'g',
  currency: 'INR',
  hidden: false,
  sortOrder: 0,
);
const sbi = Account(
  id: 'sbi',
  name: 'SBI',
  groupId: 'g',
  currency: 'INR',
  hidden: false,
  sortOrder: 1,
);
const card = Account(
  id: 'card',
  name: 'Card',
  groupId: 'g',
  currency: 'INR',
  hidden: false,
  sortOrder: 2,
  paymentDay: 10,
);
const usd = Account(
  id: 'usd',
  name: 'Dollar',
  groupId: 'g',
  currency: 'USD',
  hidden: false,
  sortOrder: 3,
);
Tx entry(
  String id,
  int amount, {
  String account = 'hdfc',
  String type = TxType.expense,
}) => Tx(
  id: id,
  type: type,
  amount: amount,
  accountId: account,
  date: 86400000 * 100,
  note: id,
  createdAt: 1,
  updatedAt: 1,
);

void main() {
  late MoreTestHost host;
  setUp(() => host = MoreTestHost());
  Finder field(String key) => find.byKey(ValueKey(key));
  String text(WidgetTester t, String key) =>
      t.widget<TextFormField>(field(key)).controller?.text ??
      t
          .widget<TextField>(
            find.descendant(of: field(key), matching: find.byType(TextField)),
          )
          .controller!
          .text;
  Future<void> tap(WidgetTester t, String label) async {
    final f = find.text(label).last;
    await t.ensureVisible(f);
    await t.tap(f);
    await host.settle(t);
  }

  Future<void> enter(WidgetTester t, String key, String value) async {
    await t.ensureVisible(field(key));
    await t.enterText(field(key), value);
    await t.pump();
  }

  Future<void> amount(WidgetTester t, String value) async {
    final f = find.byWidgetPredicate(
      (w) => w is TextField && w.decoration?.labelText == 'Amount to link (INR)',
    );
    await t.ensureVisible(f);
    await t.enterText(f, value);
    await t.pump();
  }

  Future<void> enabled(WidgetTester t, bool value) async {
    final f = find.widgetWithText(FilledButton, 'Link');
    await t.ensureVisible(f);
    expect(t.widget<FilledButton>(f).onPressed, value ? isNotNull : isNull);
  }

  Future<List<Tx>> ledger(WidgetTester t) async => (await t.runAsync(() => OrbitDao(host.db).snapshot()))!.txs;
  Future<void> refresh(WidgetTester t) async {
    await t.runAsync(() => host.goalsRepository!.refresh());
    await host.settle(t);
  }

  Future<void> boot(
    WidgetTester t, {
    String tx = 'purchase',
    bool hidden = false,
    bool refunds = false,
    String purchaseAccount = 'hdfc',
  }) async {
    await host.boot(
      t,
      route: 'goals',
      withGoals: true,
      hidden: hidden,
      testRoutes: goalsRoutes,
      groups: const [
        AccountGroup(id: 'g', name: 'Bank', kind: GroupKind.bank, sortOrder: 0),
      ],
      accounts: [hdfc, sbi, card, usd],
      txs: [
        entry('salary', 40000, type: TxType.income),
        entry('sbi-opening', 40000, account: 'sbi', type: TxType.income),
        entry('purchase', 10000, account: purchaseAccount),
        entry('card-purchase', 10000, account: 'card'),
        if (refunds) entry('refund', -4000),
      ],
    );
    await host.settle(t);
    final repo = host.goalsRepository!;
    await t.runAsync(() async {
      await repo.save(
        const Goal(
          id: 'trip',
          name: 'Trip',
          kind: Goal.planned,
          currency: 'INR',
          targetMinor: 50000,
          dueDate: null,
          nextContributionDate: '2030-01-01',
          createdAt: 1,
          updatedAt: 1,
        ),
        expectedGeneration: repo.generationToken,
        expectedRevision: null,
      );
      await repo.allocate('trip', 0, {
        'hdfc': 8000,
        'sbi': 7000,
      }, repo.generationToken);
    });
    await host.settle(t);
    if (refunds) {
      // A linked purchase gives the refund something to reverse, using the real command.
      final snapshot = repo.state.value;
      final purchase = snapshot.entries.firstWhere((e) => e.id == 'purchase');
      await t.runAsync(
        () => repo.link(
          'trip',
          snapshot.goals.single.revision,
          'purchase',
          // Seed an ordinary linked purchase through the canonical planner.
          GoalLinkEngine.defaultPlan(
            snapshot,
            snapshot.goals.single,
            purchase,
            10000,
          ),
          repo.generationToken,
        ),
      );
      await host.settle(t);
    }
    unawaited(host.nav.push<void>('goal/trip/link?tx=$tx'));
    await host.settle(t);
  }

  testWidgets(
    'manual split persists exactly, displays uncovered amount, and never changes money rows',
    (t) async {
      await boot(t);
      final before = await ledger(t);
      await tap(t, 'Choose reservations');
      expect(find.text('Use reservation in Dollar (INR)'), findsNothing);
      await enter(t, 'goal-source-hdfc', '20');
      await enter(t, 'goal-source-sbi', '30');
      await enabled(t, true);
      expect(find.textContaining('₹50.00 is not covered'), findsOneWidget);
      await tap(t, 'Link');
      // Wave28: the SBI part was reserved elsewhere, so the transfer offer appears; declining saves nothing.
      expect(
        find.text('Record a transfer SBI → HDFC for ₹30.00?'),
        findsOneWidget,
      );
      await tap(t, 'Not now');
      final snapshot = host.goalsRepository!.state.value;
      expect(snapshot.links.single.sources, {'hdfc': 2000, 'sbi': 3000});
      expect(snapshot.links.single.amountMinor, 10000);
      expect(snapshot.links.single.holdMinor, 0);
      expect(
        {for (final a in snapshot.allocations) a.accountId: a.amountMinor},
        {'hdfc': 6000, 'sbi': 4000},
      );
      expect(await ledger(t), before);
      expect(host.nav.current, 'goals');
      await host.close(t);
    },
  );

  testWidgets(
    'invalid input, sum above amount, or unavailable amount refuses; default remains explicit',
    (t) async {
      await boot(t);
      await tap(t, 'Choose reservations');
      await enter(t, 'goal-source-hdfc', '-1');
      await enabled(t, false);
      expect(
        find.textContaining('Use reservation amounts of zero or more'),
        findsOneWidget,
      );
      await enter(t, 'goal-source-hdfc', '80.001');
      await enabled(t, false);
      await enter(t, 'goal-source-hdfc', '81');
      await enter(t, 'goal-source-sbi', '0');
      await enabled(t, false);
      expect(find.textContaining('Not that much is reserved'), findsOneWidget);
      await enter(t, 'goal-source-hdfc', '70');
      await enter(t, 'goal-source-sbi', '40');
      await enabled(t, false);
      expect(
        find.textContaining('more than the linked amount'),
        findsOneWidget,
      );
      await amount(t, '120');
      await enabled(t, false); // more than the entry
      await amount(t, '100');
      await tap(t, 'Default');
      await enabled(t, true);
      await tap(t, 'Choose reservations');
      expect(text(t, 'goal-source-hdfc'), '70');
      expect(text(t, 'goal-source-sbi'), '40');
      await enabled(t, false);
      await host.close(t);
    },
  );

  testWidgets(
    'chosen split survives amount changes, snapshot refresh and tab recreation; Back clears it',
    (t) async {
      await boot(t);
      await tap(t, 'Choose reservations');
      await enter(t, 'goal-source-hdfc', '0');
      await enter(t, 'goal-source-sbi', '40');
      await amount(t, '60');
      await refresh(t);
      expect(text(t, 'goal-source-sbi'), '40');
      final first = t.state(find.byType(GoalLinkScreen));
      host.nav.openTab('home');
      await host.settle(t);
      expect(first.mounted, false);
      host.nav.openTab('more');
      await host.settle(t);
      expect(text(t, 'goal-source-hdfc'), '0');
      expect(text(t, 'goal-source-sbi'), '40');
      await tap(t, 'Link');
      expect(host.goalsRepository!.state.value.links.single.sources, {
        'sbi': 4000,
      });
      expect(host.goalsRepository!.state.value.links.single.amountMinor, 6000);
      unawaited(host.nav.push<void>('goal/trip/link?tx=card-purchase'));
      await host.settle(t);
      expect(
        find.byKey(const ValueKey('goal-hold-amount')),
        findsNothing,
      ); // default on new route
      await host.close(t);
    },
  );

  testWidgets(
    'refresh with lost or insufficient source retains draft and refuses a fallback',
    (t) async {
      await boot(t);
      final before = await ledger(t);
      await tap(t, 'Choose reservations');
      await enter(t, 'goal-source-hdfc', '0');
      await enter(t, 'goal-source-sbi', '60');
      await t.runAsync(
        () => host.db.customStatement(
          "UPDATE goal_allocations SET amountMinor = 1000 WHERE accountId = 'sbi'",
        ),
      );
      await refresh(t);
      expect(text(t, 'goal-source-sbi'), '60');
      await enabled(t, false);
      expect(find.textContaining('Not that much is reserved'), findsOneWidget);
      await t.runAsync(
        () => host.db.customStatement(
          "DELETE FROM goal_allocations WHERE accountId = 'sbi'",
        ),
      );
      await refresh(t);
      expect(text(t, 'goal-source-sbi'), '60');
      await enabled(t, false);
      expect(host.goalsRepository!.state.value.links, isEmpty);
      expect(await ledger(t), before);
      await host.close(t);
    },
  );

  testWidgets(
    'source becoming ineligible stays visible and invalid; no cross-currency selection',
    (t) async {
      await boot(t);
      await tap(t, 'Choose reservations');
      await enter(t, 'goal-source-hdfc', '0');
      await enter(t, 'goal-source-sbi', '60');
      await t.runAsync(
        () => OrbitDao(host.db).upsertAccounts([sbi.copyWith(hidden: true)]),
      );
      await refresh(t);
      expect(text(t, 'goal-source-sbi'), '60');
      await enabled(t, false);
      expect(find.textContaining('no longer eligible'), findsOneWidget);
      await host.close(t);
    },
  );

  testWidgets(
    'revision and dataset tokens survive tab recreation and refuse stale draft',
    (t) async {
      await boot(t);
      await tap(t, 'Choose reservations');
      await enter(t, 'goal-source-hdfc', '0');
      await enter(t, 'goal-source-sbi', '60');
      host.nav.openTab('home');
      await host.settle(t);
      final repo = host.goalsRepository!;
      await t.runAsync(
        () => repo.allocate('trip', repo.state.value.goals.single.revision, {
          'hdfc': 8000,
          'sbi': 6500,
        }, repo.generationToken),
      );
      await host.settle(t);
      host.nav.openTab('more');
      await host.settle(t);
      await enabled(t, false);
      expect(
        find.text('This goal changed. Reopen it before saving.'),
        findsOneWidget,
      );
      expect(text(t, 'goal-source-sbi'), '60');
      host.runtime.datasetGeneration.value++;
      await refresh(t);
      await enabled(t, false);
      expect(
        find.text('The dataset changed. Reopen this goal before saving.'),
        findsOneWidget,
      );
      expect(text(t, 'goal-source-sbi'), '60');
      expect(repo.state.value.links, isEmpty);
      await host.close(t);
    },
  );

  testWidgets(
    'transaction rechecks displayed manual plan after queued source change and rolls back',
    (t) async {
      await boot(t);
      final before = await ledger(t);
      await tap(t, 'Choose reservations');
      await enter(t, 'goal-source-hdfc', '0');
      await enter(t, 'goal-source-sbi', '60');
      await enabled(t, true);
      final entered = Completer<void>(), release = Completer<void>();
      late Future<void> change;
      await t.runAsync(() async {
        change = host.runtime.boundary.mutate(() async {
          entered.complete();
          await release.future;
          await host.db.customStatement(
            "UPDATE goal_allocations SET amountMinor = 1000 WHERE accountId = 'sbi'",
          );
        });
        await entered.future;
      });
      final button = find.widgetWithText(FilledButton, 'Link');
      await t.ensureVisible(button);
      await t.tap(button);
      await t.pump();
      expect(find.text('Linking…'), findsOneWidget);
      await t.runAsync(() async {
        release.complete();
        await change;
      });
      await host.settle(t);
      expect(find.textContaining('Not that much is reserved'), findsWidgets);
      expect(host.goalsRepository!.state.value.links, isEmpty);
      expect(host.goalsRepository!.state.value.goals.single.revision, 1);
      expect(text(t, 'goal-source-sbi'), '60');
      expect(await ledger(t), before);
      await host.close(t);
    },
  );

  testWidgets(
    'card chosen account and partial hold survive recreation and persist without release',
    (t) async {
      await boot(t, tx: 'card-purchase', hidden: true);
      expect(find.text('Amounts are visible while editing.'), findsOneWidget);
      final before = await ledger(t);
      await tap(t, 'Choose reservations');
      final dropdown = find.byType(DropdownButtonFormField<String>);
      await t.ensureVisible(dropdown);
      await t.tap(dropdown);
      await t.pumpAndSettle();
      await t.tap(find.textContaining('SBI · Available:').last);
      await host.settle(t);
      await enter(t, 'goal-hold-amount', '40');
      host.nav.openTab('home');
      await host.settle(t);
      host.nav.openTab('more');
      await host.settle(t);
      expect(text(t, 'goal-hold-amount'), '40');
      expect(find.textContaining('₹40.00 in SBI as waiting'), findsOneWidget);
      expect(find.textContaining('₹60.00 is not covered'), findsOneWidget);
      await tap(t, 'Link');
      final snapshot = host.goalsRepository!.state.value;
      expect(snapshot.links.single.sources, isEmpty);
      expect(snapshot.links.single.holdAccountId, 'sbi');
      expect(snapshot.links.single.holdMinor, 4000);
      expect(
        {for (final a in snapshot.allocations) a.accountId: a.amountMinor},
        {'hdfc': 8000, 'sbi': 7000},
      );
      expect(await ledger(t), before);
      await host.close(t);
    },
  );

  testWidgets(
    'card hold cannot exceed selected reservation and zero hold is explicit uncovered spending',
    (t) async {
      await boot(t, tx: 'card-purchase');
      await tap(t, 'Choose reservations');
      await enter(t, 'goal-hold-amount', '90');
      await enabled(t, false);
      await enter(t, 'goal-hold-amount', '0');
      await enabled(t, true);
      await tap(t, 'Link');
      final link = host.goalsRepository!.state.value.links.single;
      expect(link.sources, isEmpty);
      expect(link.holdAccountId, isNull);
      expect(link.holdMinor, 0);
      await host.close(t);
    },
  );

  testWidgets('empty amount and chosen values restore; Back drops that draft', (
    t,
  ) async {
    await boot(t);
    await tap(t, 'Choose reservations');
    await enter(t, 'goal-source-hdfc', '0');
    await enter(t, 'goal-source-sbi', '40');
    await amount(t, '');
    host.nav.openTab('home');
    await host.settle(t);
    host.nav.openTab('more');
    await host.settle(t);
    await enabled(t, false);
    expect(text(t, 'goal-source-sbi'), '40');
    final input = find.byWidgetPredicate(
      (w) => w is TextField && w.decoration?.labelText == 'Amount to link (INR)',
    );
    expect(t.widget<TextField>(input).controller!.text, '');
    await t.tap(find.byTooltip('Back'));
    await host.settle(t);
    unawaited(host.nav.push<void>('goal/trip/link?tx=purchase'));
    await host.settle(t);
    expect(find.byKey(const ValueKey('goal-source-sbi')), findsNothing);
    expect(t.widget<TextField>(find.byType(TextField)).controller!.text, '100');
    await enabled(t, true);
    await host.close(t);
  });

  testWidgets(
    'entry changing from card to bank refuses without converting the chosen hold',
    (t) async {
      await boot(t, tx: 'card-purchase');
      await tap(t, 'Choose reservations');
      await enter(t, 'goal-hold-amount', '40');
      await t.runAsync(
        () => OrbitDao(host.db).upsertTx(entry('card-purchase', 10000)),
      );
      await refresh(t);
      expect(text(t, 'goal-hold-amount'), '40');
      await enabled(t, false);
      expect(
        find.text('This entry changed. Reopen it before linking.'),
        findsOneWidget,
      );
      expect(host.goalsRepository!.state.value.links, isEmpty);
      await host.close(t);
    },
  );

  for (final hold in [false, true]) {
    for (final changeKind in ['hidden', 'deleted', 'card', 'group']) {
      testWidgets(
        'queued ${hold ? 'hold' : 'purchase'} refuses source becoming $changeKind',
        (t) async {
          await boot(
            t,
            tx: hold ? 'card-purchase' : 'purchase',
            purchaseAccount: 'sbi',
          );
          final before = await ledger(t);
          final eventsBefore = (await t.runAsync(
            () => host.db.select(host.db.goalEvents).get(),
          ))!;
          await tap(t, 'Choose reservations');
          if (hold) {
            await enter(
              t,
              'goal-hold-amount',
              '40',
            ); // HDFC default hold source
          } else {
            await enter(t, 'goal-source-hdfc', '40');
            await enter(t, 'goal-source-sbi', '0');
          }
          await enabled(t, true);
          final entered = Completer<void>(), release = Completer<void>();
          late Future<void> change;
          await t.runAsync(() async {
            change = host.runtime.boundary.mutate(() async {
              entered.complete();
              await release.future;
              final changed = switch (changeKind) {
                'hidden' => hdfc.copyWith(hidden: true),
                'deleted' => hdfc.copyWith(deleted: true),
                'card' => hdfc.copyWith(paymentDay: 10),
                _ => hdfc.copyWith(groupId: 'ineligible'),
              };
              await OrbitDao(host.db).upsertAccounts([changed]);
            });
            await entered.future;
          });
          final button = find.widgetWithText(FilledButton, 'Link');
          await t.pumpAndSettle();
          await Scrollable.ensureVisible(t.element(button), alignment: 0.5);
          await t.pumpAndSettle();
          await t.tap(button);
          await t.pump();
          expect(find.text('Linking…'), findsOneWidget);
          await t.runAsync(() async {
            release.complete();
            await change;
          });
          await host.settle(t);
          expect(host.goalsRepository!.state.value.links, isEmpty);
          expect(host.goalsRepository!.state.value.goals.single.revision, 1);
          expect(
            (await t.runAsync(() => host.db.select(host.db.goalEvents).get()))!,
            eventsBefore,
          );
          expect(
            {
              for (final a in host.goalsRepository!.state.value.allocations) a.accountId: a.amountMinor,
            },
            {'hdfc': 8000, 'sbi': 7000},
          );
          expect(await ledger(t), before);
          expect(find.textContaining('no longer eligible'), findsWidgets);
          if (hold) {
            expect(text(t, 'goal-hold-amount'), '40');
          } else {
            expect(text(t, 'goal-source-hdfc'), '40');
          }
          await host.close(t);
        },
      );
    }
  }

  for (final reserve in [false, true]) {
    testWidgets(
      'refund reservation opt-in $reserve, no purchase-source controls or money changes',
      (t) async {
        await boot(t, tx: 'refund', refunds: true);
        final before = await ledger(t);
        expect(find.text('Choose reservations'), findsNothing);
        final checkbox = find.byType(CheckboxListTile);
        expect(t.widget<CheckboxListTile>(checkbox).value, false);
        if (reserve) {
          await t.tap(checkbox);
          await t.pump();
        }
        await tap(t, 'Link');
        final link = host.goalsRepository!.state.value.links.firstWhere(
          (l) => l.txId == 'refund',
        );
        expect(link.rereservedMinor, reserve ? 4000 : 0);
        expect(link.sources, isEmpty);
        expect(link.holdMinor, 0);
        expect(await ledger(t), before);
        await host.close(t);
      },
    );
  }
}
