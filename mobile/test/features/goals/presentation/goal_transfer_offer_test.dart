// F6 wave28 (R1 ruling 33): "Record a transfer <from> → <to> for <amount>?" after a cross-account goal link.
// The offer only opens the normal editor prefilled through GoalTransferPrefill; nothing is saved without the user.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/features/goals/data/goals_repository.dart';
import 'package:orbit/features/goals/domain/goal.dart';
import 'package:orbit/features/goals/domain/goal_link_engine.dart';
import 'package:orbit/features/goals/presentation/goal_editor_action.dart';
import 'package:orbit/features/goals/presentation/goals_routes.dart';
import 'package:orbit/shared/ledger/data/entry_extensions.dart';
import 'package:orbit/shared/ledger/domain/models.dart';

import '../../more/more_test_host.dart';
import '../../transactions/money_harness.dart' as money;

// Synthetic data only.
const bankGroup = AccountGroup(
  id: 'g',
  name: 'Bank',
  kind: GroupKind.cash,
  sortOrder: 0,
);
const hdfc = Account(
  id: 'hdfc',
  name: 'HDFC',
  groupId: 'g',
  currency: 'INR',
  hidden: false,
  sortOrder: 0,
);
const icici = Account(
  id: 'icici',
  name: 'ICICI',
  groupId: 'g',
  currency: 'INR',
  hidden: false,
  sortOrder: 1,
);
Tx _tx(String id, String type, String account, int amount, String note) => Tx(
  id: id,
  type: type,
  date: 86400000 * 100,
  accountId: account,
  amount: amount,
  note: note,
  createdAt: 1,
  updatedAt: 1,
);

const _goa = Goal(
  id: 'goa',
  name: 'Goa',
  kind: Goal.saving,
  currency: 'INR',
  targetMinor: 6000000,
  dueDate: null,
  nextContributionDate: '2030-01-31',
  createdAt: 1,
  updatedAt: 1,
);

void main() {
  group('offers (pure)', () {
    final hotel = _tx('hotel', TxType.expense, 'icici', 800000, 'Hotel');
    test('one offer per reservation released in another account, exact released amount, sorted', () {
      expect(
        goalTransferOffers('L', GoalLink.purchase, {
          'sbi': 200000,
          'hdfc': 600000,
        }, hotel),
        [
          const GoalTransferOffer('L', 'hdfc', 'icici', 600000),
          const GoalTransferOffer('L', 'sbi', 'icici', 200000),
        ],
      );
      expect(
        goalTransferOffers('L', GoalLink.withdrawal, {
          'hdfc': 5,
        }, hotel).single.amountMinor,
        5,
      );
    });
    test('same account, card holds (no sources) and refunds offer nothing', () {
      expect(
        goalTransferOffers('L', GoalLink.purchase, {'icici': 800000}, hotel),
        isEmpty,
      );
      expect(
        goalTransferOffers('L', GoalLink.purchase, const {}, hotel),
        isEmpty,
      );
      expect(
        goalTransferOffers('L', GoalLink.refund, {'hdfc': 1}, hotel),
        isEmpty,
      );
    });
    test('preset names the provider kind, link and source account', () {
      const o = GoalTransferOffer('3f2a-uuid', 'hdfc', 'icici', 1);
      expect(o.preset, 'prefill:goal-transfer:3f2a-uuid:hdfc');
      expect(
        GoalTransferPrefill.lazy(() => throw StateError('unused')).kind,
        'goal-transfer',
      );
    });
  });

  group('offer after linking', () {
    late MoreTestHost host;
    setUp(() => host = MoreTestHost());

    Future<void> boot(WidgetTester t, {bool hidden = false}) async {
      await host.boot(
        t,
        route: 'goals',
        withGoals: true,
        hidden: hidden,
        accounts: [hdfc, icici],
        groups: [bankGroup],
        testRoutes: goalsRoutes,
        txs: [
          _tx('salary', TxType.income, 'hdfc', 5000000, 'Salary'),
          _tx('pay2', TxType.income, 'icici', 1000000, 'Bonus'),
          _tx('hotel', TxType.expense, 'icici', 800000, 'Hotel'),
          _tx('cafe', TxType.expense, 'hdfc', 50000, 'Cafe'),
        ],
      );
      await host.settle(t);
      final repo = host.goalsRepository!;
      await t.runAsync(() async {
        await repo.save(
          _goa,
          expectedGeneration: repo.generationToken,
          expectedRevision: null,
        );
        await repo.allocate('goa', 0, {'hdfc': 3000000}, repo.generationToken);
      });
      await host.settle(t);
    }

    Future<void> tap(WidgetTester t, String text) async {
      final f = find.text(text).last;
      await t.ensureVisible(f);
      await t.tap(f);
      await host.settle(t);
    }

    Future<int> entryCount(WidgetTester t) async => (await t.runAsync(() => host.db.select(host.db.txs).get()))!.length;

    Future<void> linkHotel(WidgetTester t) async {
      unawaited(host.nav.push<void>('goalLink?tx=hotel'));
      await host.settle(t);
      await tap(t, 'Goa');
      await tap(t, 'Link');
    }

    testWidgets('Not now: link kept, screen closes, no editor and no entry', (
      t,
    ) async {
      await boot(t);
      await linkHotel(t);
      expect(
        find.text('Record a transfer HDFC → ICICI for ₹8,000.00?'),
        findsOneWidget,
      );
      expect(
        find.textContaining('nothing is saved unless you save it'),
        findsOneWidget,
      );
      final link = host.goalsRepository!.state.value.links.single;
      expect(link.sources, {
        'hdfc': 800000,
      }); // default: largest reservation (PLAN rev 3)
      expect(await entryCount(t), 4);
      await tap(t, 'Not now');
      expect(host.nav.current, 'goals');
      expect(await entryCount(t), 4);
      expect(host.goalsRepository!.state.value.links, hasLength(1));
      await host.close(t);
    });

    testWidgets(
      'Record transfer opens the editor launch for this link and source only; nothing saved',
      (t) async {
        await boot(t);
        await linkHotel(t);
        final link = host.goalsRepository!.state.value.links.single;
        await tap(t, 'Record transfer');
        final route = Uri.parse(host.nav.current);
        expect(route.path, 'edit/new');
        expect(
          route.queryParameters['preset'],
          'prefill:goal-transfer:${link.id}:hdfc',
        );
        expect(
          await entryCount(t),
          4,
          reason: 'only the editor is opened; the owner saves',
        );
        await host.close(t);
      },
    );

    testWidgets(
      'hidden amounts: the offer masks the amount although the link screen reveals while editing',
      (t) async {
        await boot(t, hidden: true);
        await linkHotel(t);
        expect(
          find.text('Record a transfer HDFC → ICICI for ••••?'),
          findsOneWidget,
        );
        expect(find.textContaining('8,000'), findsNothing);
        await tap(t, 'Not now');
        await host.close(t);
      },
    );

    testWidgets(
      'a link from the account that held the reservation offers nothing',
      (t) async {
        await boot(t);
        unawaited(host.nav.push<void>('goalLink?tx=cafe'));
        await host.settle(t);
        await tap(t, 'Goa');
        await tap(t, 'Link');
        expect(find.textContaining('Record a transfer'), findsNothing);
        expect(host.nav.current, 'goals');
        expect(host.goalsRepository!.state.value.links.single.sources, {
          'hdfc': 50000,
        });
        await host.close(t);
      },
    );
  });

  group('prefill in the real editor', () {
    Future<(money.MoneyHarness, String)> boot(WidgetTester t) async {
      final h = money.MoneyHarness();
      await h.boot(
        t,
        'txs',
        data: OrbitData(
          groups: const [],
          accounts: const [],
          categories: const [],
          recurring: const [],
          currencies: const [],
          txs: [
            _tx('pay', TxType.income, 'bank', 100000, 'Pay'),
            _tx('shop', TxType.expense, 'cash', 45000, 'Shop'),
          ],
        ),
        extensions: EditorExtensions(
          prefills: [GoalTransferPrefill.lazy(() => h.runtime)],
        ),
      );
      late String linkId;
      await t.runAsync(() async {
        final repo = GoalsRepository.of(h.runtime);
        await repo.refresh();
        await repo.save(
          _goa,
          expectedGeneration: repo.generationToken,
          expectedRevision: null,
        );
        await repo.allocate('goa', 0, {'bank': 60000}, repo.generationToken);
        linkId = await repo.link(
          'goa',
          1,
          'shop',
          const LinkPlan(
            role: GoalLink.purchase,
            amount: 45000,
            sources: {'bank': 45000},
          ),
          repo.generationToken,
        );
      });
      await h.settle(t);
      return (h, linkId);
    }

    testWidgets(
      'fills a transfer Bank → Cash for the released amount; saved only by Save',
      (t) async {
        final (h, linkId) = await boot(t);
        expect(h.store.state.txs, hasLength(2));
        unawaited(
          h.nav.newTx<void>(preset: 'prefill:goal-transfer:$linkId:bank'),
        );
        await h.settle(t);
        expect(find.text('₹ 450.00'), findsOneWidget);
        expect(find.text('Bank'), findsWidgets);
        expect(find.text('Cash'), findsWidgets);
        expect(
          h.store.state.txs,
          hasLength(2),
          reason: 'opening the editor saves nothing',
        );
        final save = find.widgetWithText(FilledButton, 'Save');
        await t.ensureVisible(save);
        await t.pump();
        await h.tap(t, save);
        for (var i = 0; i < 500 && (i < 5 || find.byType(CircularProgressIndicator).evaluate().isNotEmpty); i++) {
          await t.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 10)),
          );
          await t.pump();
        }
        await h.settle(t);
        final saved = h.store.state.txs.where((x) => x.type == TxType.transfer).single;
        expect(
          (saved.accountId, saved.toAccountId, saved.amount, saved.note),
          ('bank', 'cash', 45000, 'Goal: Goa'),
        );
        expect(h.store.state.txs, hasLength(3));
        await h.close(t);
      },
    );

    testWidgets(
      'provider: null for a wrong source, an unknown link, a bad id, and after unlink',
      (t) async {
        final (h, linkId) = await boot(t);
        final p = GoalTransferPrefill(h.runtime);
        expect(
          appEditorExtensions(h.runtime).prefill('goal-transfer'),
          isA<GoalTransferPrefill>(),
          reason: 'the app registers the F6 provider (ruling 33)',
        );
        await t.runAsync(() async {
          final ok = await p.load('$linkId:bank');
          expect(
            (ok!.type, ok.accountId, ok.toAccountId, ok.amountMinor, ok.source),
            (TxType.transfer, 'bank', 'cash', 45000, null),
          );
          expect(
            await p.load('$linkId:cash'),
            isNull,
            reason: 'the paying account is not a source',
          );
          expect(await p.load('nope:bank'), isNull);
          expect(await p.load('no-colon'), isNull);
          expect(await p.load('$linkId:'), isNull);
          final repo = GoalsRepository.of(h.runtime);
          await repo.refresh();
          final goal = repo.state.value.goals.single;
          await repo.unlink('goa', goal.revision, linkId, repo.generationToken);
          expect(await p.load('$linkId:bank'), isNull);
        });
        await h.settle(t);
        unawaited(
          h.nav.newTx<void>(preset: 'prefill:goal-transfer:$linkId:bank'),
        );
        await h.settle(t);
        expect(find.textContaining('no longer available'), findsOneWidget);
        expect(h.store.state.txs, hasLength(2));
        await h.close(t);
      },
    );
  });
}
