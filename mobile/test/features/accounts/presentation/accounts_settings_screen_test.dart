import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/core/design_system/components.dart';
import 'package:orbit/core/theme/theme.dart';
import 'package:orbit/shared/ledger/data/ledger_store.dart';
import 'package:orbit/shared/ledger/domain/models.dart';

import '../../more/more_test_host.dart';

const cashGroup = AccountGroup(
  id: 'g',
  name: 'Cash group',
  kind: GroupKind.cash,
  sortOrder: 0,
);
const bankGroup = AccountGroup(
  id: 'bank',
  name: 'Bank group',
  kind: GroupKind.bank,
  sortOrder: 1,
);
Account account(
  String id, {
  String group = 'g',
  int order = 0,
  bool hidden = false,
  bool deleted = false,
}) => Account(
  id: id,
  name: 'Account $id',
  groupId: group,
  currency: 'INR',
  hidden: hidden,
  deleted: deleted,
  sortOrder: order,
);

class _RefuseAccounts extends LedgerGuards {
  @override
  Future<String?> accountIssue(List<Account> accounts) async => 'Synthetic account change refused.';
}

void main() {
  late MoreTestHost host;
  setUp(() => host = MoreTestHost());

  Future<void> mode(WidgetTester t, String name) async {
    await t.tap(find.byTooltip('Account options'));
    await host.settle(t);
    await t.tap(find.text(name));
    await host.settle(t);
  }

  testWidgets(
    'empty Accounts Setting keeps Add, options, tabs and hidden-amount Back',
    (t) async {
      await host.boot(
        t,
        route: 'accountsSetting',
        hidden: true,
        groups: [cashGroup],
      );
      expect(find.text('Accounts Setting'), findsOneWidget);
      expect(find.text('Cash group'), findsNothing);
      expect(find.byTooltip('Add account'), findsOneWidget);
      expect(find.byTooltip('Account options'), findsOneWidget);
      expect(find.text('Money'), findsOneWidget);
      await t.tap(find.byTooltip('Back'));
      await host.settle(t);
      expect(host.nav.current, 'more');
      expect(find.byTooltip('Show amounts'), findsOneWidget);
      await host.close(t);
    },
  );

  testWidgets(
    'account groups include hidden live rows, exclude deleted, and Add/edit use M2 account routes',
    (t) async {
      await host.boot(
        t,
        route: 'accountsSetting',
        groups: [cashGroup, bankGroup],
        accounts: [
          account('a/b & c'),
          account('hidden', hidden: true),
          account('old', group: 'bank', deleted: true),
        ],
      );
      expect(find.text('Cash group'), findsOneWidget);
      expect(find.text('Bank group'), findsNothing);
      expect(find.text('Account hidden'), findsOneWidget);
      expect(find.text('Account old'), findsNothing);
      await t.tap(find.byTooltip('Add account'));
      await host.settle(t);
      expect(host.nav.current, 'accountEdit/new');
      host.nav.key.currentState!.pop();
      await host.settle(t);
      await t.tap(find.text('Account a/b & c'));
      await host.settle(t);
      expect(Uri.parse(host.nav.current).pathSegments, [
        'accountEdit',
        'a/b & c',
      ]);
      await host.close(t);
    },
  );

  testWidgets(
    'Show/Hide persists hidden flags and toolbar Back/Done exit modes while system Back leaves the page',
    (t) async {
      await host.boot(
        t,
        route: 'accountsSetting',
        groups: [cashGroup],
        accounts: [account('a')],
      );
      await mode(t, 'Show/Hide');
      expect(find.byTooltip('Add account'), findsNothing);
      await t.tap(find.text('Account a'));
      await host.settle(t);
      expect(host.store.state.accounts.single.hidden, isTrue);
      expect(find.byIcon(Icons.visibility_off_outlined), findsOneWidget);
      expect(
        (await t.runAsync(host.store.dao.snapshot))!.accounts.single.hidden,
        isTrue,
      );
      await t.tap(find.byTooltip('Back'));
      await host.settle(t);
      expect(host.nav.current, 'accountsSetting');
      expect(find.text('Accounts Setting'), findsOneWidget);
      await mode(t, 'Modify Orders');
      await t.tap(find.text('Done'));
      await host.settle(t);
      expect(find.text('Accounts Setting'), findsOneWidget);
      await mode(t, 'Show/Hide');
      await host.nav.key.currentState!.maybePop();
      await host.settle(t);
      expect(host.nav.current, 'more');
      await host.close(t);
    },
  );

  testWidgets(
    'Delete cancels then soft-deletes the account and preserves its transactions',
    (t) async {
      final now = DateTime(2026, 11, 5).millisecondsSinceEpoch;
      final tx = Tx(
        id: 't',
        type: TxType.expense,
        date: now,
        accountId: 'a',
        amount: 100,
        createdAt: now,
        updatedAt: now,
      );
      await host.boot(
        t,
        route: 'accountsSetting',
        groups: [cashGroup],
        accounts: [account('a')],
        txs: [tx],
      );
      await mode(t, 'Delete');
      await t.tap(find.text('Account a'));
      await host.settle(t);
      expect(find.text('Delete Account a?'), findsOneWidget);
      expect(
        find.text(
          'The account can be restored from Deleted accounts. Its transactions stay.',
        ),
        findsOneWidget,
      );
      await t.tap(find.text('Cancel'));
      await host.settle(t);
      expect(host.store.state.accounts.single.deleted, isFalse);
      await t.tap(find.text('Account a'));
      await host.settle(t);
      await t.tap(find.widgetWithText(TextButton, 'Delete'));
      await host.settle(t);
      expect(find.text('Account a'), findsNothing);
      final saved = (await t.runAsync(host.store.dao.snapshot))!;
      expect(saved.accounts.single.deleted, isTrue);
      expect(saved.txs.single, tx);
      await host.close(t);
    },
  );

  testWidgets(
    'Modify Orders changes only sibling ordering, handles boundaries and retains the edit action',
    (t) async {
      await host.boot(
        t,
        route: 'accountsSetting',
        groups: [cashGroup, bankGroup],
        accounts: [
          account('a', order: 4),
          account('b', order: 19),
          account('other', group: 'bank', order: 40),
        ],
      );
      await mode(t, 'Modify Orders');
      Future<void> move(String direction) async {
        await t.tap(
          find.descendant(
            of: find.byKey(const ValueKey('a')),
            matching: find.byIcon(Icons.drag_handle),
          ),
        );
        await host.settle(t);
        await t.tap(find.text(direction));
        await host.settle(t);
      }

      await move('Move up');
      expect(host.store.state.accountById['b']!.sortOrder, 19);
      await move('Move down');
      expect(host.store.state.accountById['a']!.sortOrder, 5);
      expect(host.store.state.accountById['b']!.sortOrder, 4);
      expect(host.store.state.accountById['other']!.sortOrder, 40);
      expect(
        t.getTopLeft(find.text('Account b')).dy,
        lessThan(t.getTopLeft(find.text('Account a')).dy),
      );
      expect(find.byType(ManagementRow), findsNWidgets(3));
      await t.tap(find.bySemanticsLabel('Edit Account a'));
      await host.settle(t);
      expect(host.nav.current, 'accountEdit/a');
      await host.close(t);
    },
  );

  testWidgets('visibility and deletion retain LedgerStore account guards', (
    t,
  ) async {
    await host.boot(
      t,
      route: 'accountsSetting',
      groups: [cashGroup],
      accounts: [account('a')],
    );
    host.store.guards = _RefuseAccounts();
    final messages = <String>[];
    final subscription = host.store.messages.listen(messages.add);
    await mode(t, 'Show/Hide');
    await t.tap(find.text('Account a'));
    await host.settle(t);
    expect(host.store.state.accounts.single.hidden, isFalse);
    await t.tap(find.text('Done'));
    await host.settle(t);
    await mode(t, 'Delete');
    await t.tap(find.text('Account a'));
    await host.settle(t);
    await t.tap(find.widgetWithText(TextButton, 'Delete'));
    await host.settle(t);
    expect(host.store.state.accounts.single.deleted, isFalse);
    expect(messages, [
      'Synthetic account change refused.',
      'Synthetic account change refused.',
    ]);
    await t.runAsync(subscription.cancel);
    await host.close(t);
  });

  for (final brightness in Brightness.values) {
    testWidgets('group headers use theme surface roles in ${brightness.name} theme', (t) async {
      final theme = orbitTheme(brightness: brightness);
      await host.boot(
        t,
        route: 'accountsSetting',
        groups: [cashGroup, bankGroup],
        accounts: [
          account('a'),
          account('b', group: 'bank'),
        ],
        theme: theme,
      );
      for (final id in ['g', 'bank']) {
        final header = find.byKey(ValueKey('group:$id'));
        expect(t.widget<Container>(header).color, theme.colorScheme.surfaceContainerLow);
        final label = t.widget<Text>(find.descendant(of: header, matching: find.byType(Text)));
        expect(label.style?.color, theme.colorScheme.onSurfaceVariant);
      }
      if (brightness == Brightness.dark) {
        // The dark rendering is unchanged from the legacy constants.
        expect(t.widget<Container>(find.byKey(const ValueKey('group:g'))).color, Palette.card);
      } else {
        expect(t.widget<Container>(find.byKey(const ValueKey('group:g'))).color, isNot(Palette.card));
      }
      await host.close(t);
    });
  }
}
