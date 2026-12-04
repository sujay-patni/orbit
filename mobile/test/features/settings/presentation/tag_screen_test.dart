import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/shared/ledger/data/ledger_store.dart';
import 'package:orbit/shared/ledger/domain/models.dart';

import '../../more/more_test_host.dart';

class _RefuseTag extends LedgerGuards {
  @override
  Future<String?> tagIssue(String id) async => 'Linked shared tag cannot be deleted.';
}

void main() {
  late MoreTestHost host;
  setUp(() => host = MoreTestHost());

  Future<void> saveName(WidgetTester t, String name) async {
    await t.enterText(find.byType(TextField), name);
    await t.pump();
    await t.tap(find.text('OK'));
    await host.settle(t);
  }

  testWidgets('empty Tags keeps its actions and Back preserves the privacy policy', (
    t,
  ) async {
    await host.boot(t, route: 'tags', hidden: true);
    expect(find.text('No data available.'), findsOneWidget);
    expect(find.byIcon(Icons.sell_outlined), findsOneWidget);
    expect(find.text('Money'), findsOneWidget);
    await t.tap(find.byTooltip('Back'));
    await host.settle(t);
    expect(host.nav.current, 'more');
    expect(find.byTooltip('Show amounts'), findsOneWidget);
    await host.close(t);
  });

  testWidgets(
    'add trims names, rejects blank, cancel preserves and rename retains ID/order',
    (t) async {
      await host.boot(t, route: 'tags');
      await t.tap(find.byTooltip('Add tag'));
      await host.settle(t);
      await t.enterText(find.byType(TextField), '  ');
      await t.pump();
      await t.tap(find.text('OK'));
      await host.settle(t);
      expect(find.byType(TextField), findsOneWidget);
      await saveName(t, '  Trip  ');
      final original = host.store.state.tags.single;
      expect(original.name, 'Trip');
      expect(original.sortOrder, 1);
      await t.tap(find.text('Trip'));
      await host.settle(t);
      expect(find.text('Rename Tag'), findsOneWidget);
      await saveName(t, 'Holiday');
      expect(host.store.state.tags.single.id, original.id);
      expect(host.store.state.tags.single.sortOrder, original.sortOrder);
      await t.tap(find.byTooltip('Edit Holiday'));
      await host.settle(t);
      await t.enterText(find.byType(TextField), 'Discard this');
      await t.tap(find.text('CANCEL'));
      await host.settle(t);
      expect(host.store.state.tags.single.name, 'Holiday');
      expect(
        (await t.runAsync(host.store.dao.snapshot))!.tags.single.name,
        'Holiday',
      );
      await host.close(t);
    },
  );

  testWidgets(
    'tag counts use exact comma-separated IDs and system tags stay hidden',
    (t) async {
      const account = Account(
        id: 'a',
        name: 'Cash',
        groupId: 'g',
        currency: 'INR',
        hidden: false,
        sortOrder: 0,
      );
      final now = DateTime(2026, 11, 5).millisecondsSinceEpoch;
      Tx tx(String id, String tags) => Tx(
        id: id,
        type: TxType.expense,
        date: now,
        accountId: 'a',
        amount: 100,
        tags: tags,
        createdAt: now,
        updatedAt: now,
      );
      await host.boot(
        t,
        route: 'tags',
        accounts: [account],
        groups: const [
          AccountGroup(
            id: 'g',
            name: 'Cash',
            kind: GroupKind.cash,
            sortOrder: 0,
          ),
        ],
        tags: const [
          Tag(id: 't', name: 'Trip', sortOrder: 0),
          Tag(id: 'system_prepayment', name: 'Reserved', sortOrder: 1),
        ],
        txs: [tx('one', 't,t'), tx('two', 't,tt'), tx('three', 'tt')],
      );
      expect(find.text('Trip'), findsOneWidget);
      expect(find.text('2'), findsOneWidget);
      expect(find.text('Reserved'), findsNothing);
      await host.close(t);
    },
  );

  testWidgets(
    'delete confirms and cancels, respects ledger tag guard, then deletes after guard permits',
    (t) async {
      await host.boot(
        t,
        route: 'tags',
        tags: const [Tag(id: 't', name: 'Trip', sortOrder: 0)],
      );
      await t.tap(find.byTooltip('Delete Trip'));
      await host.settle(t);
      expect(find.text('Delete tag?'), findsOneWidget);
      await t.tap(find.text('Cancel'));
      await host.settle(t);
      expect(find.text('Trip'), findsOneWidget);
      host.store.guards = _RefuseTag();
      final messages = <String>[];
      final subscription = host.store.messages.listen(messages.add);
      await t.tap(find.byTooltip('Delete Trip'));
      await host.settle(t);
      await t.tap(find.text('Delete'));
      await host.settle(t);
      expect(messages, ['Linked shared tag cannot be deleted.']);
      expect(find.text('Trip'), findsOneWidget);
      host.store.guards = const _NoTagGuard();
      await t.tap(find.byTooltip('Delete Trip'));
      await host.settle(t);
      await t.tap(find.text('Delete'));
      await host.settle(t);
      expect(find.text('No data available.'), findsOneWidget);
      expect((await t.runAsync(host.store.dao.snapshot))!.tags, isEmpty);
      await t.runAsync(subscription.cancel);
      await host.close(t);
    },
  );
}

class _NoTagGuard extends LedgerGuards {
  const _NoTagGuard();
}
