import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/core/routing/navigation.dart';
import 'package:orbit/features/accounts/presentation/account_edit_screen.dart';
import 'package:orbit/shared/ledger/data/ledger_store.dart';
import 'package:orbit/shared/ledger/domain/models.dart';

import '../../transactions/money_goal_fixture.dart';
import '../../transactions/money_harness.dart';

Finder field(String label) => find.byWidgetPredicate(
  (w) => w is TextField && w.decoration?.labelText == label,
);
OrbitData seed() => OrbitData(
  groups: [],
  accounts: [],
  categories: [],
  currencies: [],
  recurring: [],
  txs: [
    Tx(
      id: 'opening',
      type: TxType.income,
      accountId: 'cash',
      amount: 1000,
      date: DateTime.now().millisecondsSinceEpoch,
      createdAt: 1,
      updatedAt: 1,
    ),
  ],
);

class _Refuse extends LedgerGuards {
  @override
  Future<String?> accountIssue(List<Account> accounts) async => 'Linked account cannot be edited.';
}

Future<void> save(WidgetTester t, MoneyHarness h) async {
  await h.tap(t, find.widgetWithText(FilledButton, 'Save'));
  await h.settle(t);
}

void main() {
  test('signed account amount matches HALF_UP and rejects invalid/out-of-range input', () {
    expect(parseSignedAccountAmount(''), 0);
    expect(parseSignedAccountAmount('-'), 0);
    expect(parseSignedAccountAmount(' -1,234.565 '), -123457);
    expect(parseSignedAccountAmount('1.005'), 101);
    expect(parseSignedAccountAmount('1..2'), isNull);
    expect(parseSignedAccountAmount('92233720368547758.08'), isNull);
  });

  testWidgets(
    'new account validates fields and atomically posts signed opening Difference',
    (t) async {
      final h = MoneyHarness();
      await h.boot(t, 'accountEdit/new', previous: 'accounts');
      await save(t, h);
      expect(find.text('Enter a name.'), findsOneWidget);
      await t.enterText(field('Name'), '  New account  ');
      await t.enterText(field('Amount'), '1..2');
      await save(t, h);
      expect(find.text("Amount isn't a number."), findsOneWidget);
      await t.enterText(field('Amount'), '-12.345');
      final id = OrbitRouteUiState.of(t.element(find.byType(AccountEditScreen))).read<String>('accountEdit.id');
      await save(t, h);
      expect(h.nav.current, 'accounts');
      final account = h.store.state.accountById[id]!;
      expect(account.name, 'New account');
      expect(h.store.state.balances[id], -1235);
      final adjustment = h.store.state.txs.single;
      expect(
        (
          adjustment.note,
          adjustment.type,
          adjustment.amount,
          adjustment.categoryId,
        ),
        ('Difference', TxType.expense, 1235, SystemCategories.openingExpense),
      );
      await h.close(t);
    },
  );

  testWidgets(
    'existing Save uses fresh ledger balance and nullable description clears',
    (t) async {
      final h = MoneyHarness();
      await h.boot(t, 'accountEdit/cash', previous: 'accounts', data: seed());
      await t.enterText(field('Name'), 'Renamed');
      await t.enterText(field('Amount'), '20');
      await t.enterText(field('Description'), '   ');
      await t.runAsync(
        () => h.store.updateTxs([
          h.store.state.txs.single.copyWith(amount: 1500),
        ]),
      );
      await h.settle(t);
      await save(t, h);
      expect(h.nav.current, 'accounts');
      expect(h.store.state.balances['cash'], 2000);
      expect(
        h.store.state.txs.singleWhere((t) => t.note == 'Difference').amount,
        500,
      );
      expect(
        (
          h.store.state.accountById['cash']!.name,
          h.store.state.accountById['cash']!.note,
        ),
        ('Renamed', null),
      );
      await h.close(t);
    },
  );

  testWidgets(
    'guard refusal retains editor draft and changes neither account nor balance',
    (t) async {
      final h = MoneyHarness();
      await h.boot(
        t,
        'accountEdit/cash',
        previous: 'accounts',
        data: seed(),
        guards: _Refuse(),
      );
      await t.enterText(field('Name'), 'Refused draft');
      await t.enterText(field('Amount'), '99');
      await save(t, h);
      expect(h.nav.current, 'accountEdit/cash');
      expect(find.text('Linked account cannot be edited.'), findsOneWidget);
      expect(
        t.widget<TextField>(field('Name')).controller!.text,
        'Refused draft',
      );
      expect(h.store.state.accountById['cash']!.name, 'Cash');
      expect(h.store.state.balances['cash'], 1000);
      expect(h.store.state.txs, hasLength(1));
      await h.close(t);
    },
  );

  testWidgets(
    'saved new intent/id/draft survives tab return and Back cancels',
    (t) async {
      final h = MoneyHarness();
      await h.boot(t, 'accountEdit/new', previous: 'accounts');
      await t.enterText(field('Name'), 'Unsubmitted');
      await t.enterText(field('Amount'), '7.50');
      final id = OrbitRouteUiState.of(t.element(find.byType(AccountEditScreen))).read<String>('accountEdit.id');
      h.nav.openTab('more');
      await t.pumpAndSettle();
      h.nav.openTab('money');
      await h.settle(t);
      expect(
        t.widget<TextField>(field('Name')).controller!.text,
        'Unsubmitted',
      );
      expect(t.widget<TextField>(field('Amount')).controller!.text, '7.50');
      expect(
        OrbitRouteUiState.of(t.element(find.byType(AccountEditScreen))).read<String>('accountEdit.id'),
        id,
      );
      await t.binding.handlePopRoute();
      await h.settle(t);
      expect(h.store.state.accountById[id], isNull);
      expect(h.store.state.txs, isEmpty);
      unawaited(h.nav.push<void>('accountEdit/new'));
      await h.settle(t);
      expect(t.widget<TextField>(field('Name')).controller!.text, '');
      expect(
        OrbitRouteUiState.of(t.element(find.byType(AccountEditScreen))).read<String>('accountEdit.id'),
        isNot(id),
      );
      await h.close(t);
    },
  );

  testWidgets(
    'explicit None payment survives return and card fields clear when group changes',
    (t) async {
      final h = MoneyHarness();
      await h.boot(t, 'accounts');
      await t.runAsync(() async {
        await h.store.saveGroup(
          const AccountGroup(
            id: 'cards',
            name: 'Cards',
            kind: GroupKind.card,
            sortOrder: 1,
          ),
        );
        await h.store.saveAccount(
          cash.copyWith(
            groupId: 'cards',
            statementDay: 12,
            paymentDay: 25,
            payFromAccountId: 'bank',
          ),
        );
      });
      await h.settle(t);
      unawaited(h.nav.push<void>('accountEdit/cash'));
      await h.settle(t);
      await h.tap(t, find.text('Payment'));
      await t.pumpAndSettle();
      await h.tap(t, find.text('—'));
      await t.pumpAndSettle();
      final bucket = OrbitRouteUiState.of(
        t.element(find.byType(AccountEditScreen)),
      );
      expect(bucket.contains('accountEdit.payFrom'), isTrue);
      expect(bucket.read<String>('accountEdit.payFrom'), isNull);
      h.nav.openTab('more');
      await t.pumpAndSettle();
      h.nav.openTab('money');
      await h.settle(t);
      expect(
        OrbitRouteUiState.of(t.element(find.byType(AccountEditScreen))).read<String>('accountEdit.payFrom'),
        isNull,
      );
      await h.tap(t, find.text('Group'));
      await t.pumpAndSettle();
      await h.tap(t, find.widgetWithText(TextButton, 'Bank'));
      await t.pumpAndSettle();
      await save(t, h);
      final a = h.store.state.accountById['cash']!;
      expect(
        (a.groupId, a.statementDay, a.paymentDay, a.payFromAccountId),
        ('g', null, null, null),
      );
      await h.close(t);
    },
  );

  testWidgets(
    'real reservations lock currency; editor reveals amounts locally',
    (t) async {
      final h = MoneyHarness();
      await h.boot(t, 'accountEdit/cash', previous: 'accounts', data: seed());
      await reserve(t, h, 300);
      h.hidden.value = true;
      await t.pumpAndSettle();
      expect(find.text('Amounts are visible while editing.'), findsOneWidget);
      expect(t.widget<TextField>(field('Amount')).controller!.text, '10');
      await h.tap(t, find.widgetWithText(TextButton, '₹'));
      await t.pumpAndSettle();
      expect(
        find.text(
          'Money in this account is reserved for goals. Release those reservations in Goals before changing its currency.',
        ),
        findsOneWidget,
      );
      await h.tap(t, find.text('OK'));
      await t.pumpAndSettle();
      await h.close(t);
    },
  );

  testWidgets(
    'dataset replacement refuses stale draft rather than treating it as a new account',
    (t) async {
      final h = MoneyHarness();
      await h.boot(t, 'accountEdit/cash', previous: 'accounts', data: seed());
      await t.enterText(field('Name'), 'Stale draft');
      await t.enterText(field('Amount'), '50');
      h.runtime.datasetGeneration.value++;
      await h.settle(t);
      await save(t, h);
      expect(
        find.text('Your data was replaced. Review this account before saving.'),
        findsOneWidget,
      );
      expect(h.store.state.accountById['cash']!.name, 'Cash');
      expect(h.store.state.txs, hasLength(1));
      await h.close(t);
    },
  );

  testWidgets(
    'delete confirmation can cancel and confirmed deletion keeps ledger history',
    (t) async {
      final h = MoneyHarness();
      await h.boot(t, 'accountEdit/cash', previous: 'accounts', data: seed());
      await h.tap(t, find.byTooltip('Delete account'));
      await t.pumpAndSettle();
      await h.tap(t, find.text('Cancel'));
      await t.pumpAndSettle();
      expect(h.store.state.accountById['cash']!.deleted, isFalse);
      await h.tap(t, find.byTooltip('Delete account'));
      await t.pumpAndSettle();
      await h.tap(t, find.widgetWithText(TextButton, 'Delete'));
      await h.settle(t);
      expect(h.nav.current, 'accounts');
      expect(h.store.state.accountById['cash']!.deleted, isTrue);
      expect(h.store.state.txs.single.id, 'opening');
      await h.close(t);
    },
  );
}
