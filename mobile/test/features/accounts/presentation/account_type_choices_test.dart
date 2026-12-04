// 0.6 F4 PLAN §18.12 (owner: "Only these 5, fix sample"): account types are Accounts, Cash, Cards, Investments and
// Shared. Older kinds stay valid data, and an account whose group has one still edits and keeps it.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/shared/ledger/domain/models.dart';

import '../../more/more_test_host.dart';
import '../../transactions/money_harness.dart';

void main() {
  test('Add account offers exactly the five types, in order', () {
    expect(GroupKind.choices, const [
      (GroupKind.bank, 'Accounts'),
      (GroupKind.cash, 'Cash'),
      (GroupKind.card, 'Cards'),
      (GroupKind.investment, 'Investments'),
      (GroupKind.shared, 'Shared'),
    ]);
  });

  test('an existing group keeps its own older kind, and only that one', () {
    expect(GroupKind.choicesFor(null), GroupKind.choices);
    expect(GroupKind.choicesFor(GroupKind.card), GroupKind.choices);
    expect(GroupKind.choicesFor(GroupKind.savings), [...GroupKind.choices, (GroupKind.savings, 'Savings')]);
    expect(GroupKind.choicesFor(GroupKind.loan).last, (GroupKind.loan, 'Loan'));
    expect(GroupKind.labelOf(GroupKind.wallet), 'Top-Up/Prepaid');
    expect(GroupKind.labelOf('future-kind'), 'future-kind');
  });

  testWidgets('an account in a group of an older kind still edits; its group and kind are kept', (t) async {
    final h = MoneyHarness();
    await h.boot(t, 'accountEdit/cash', previous: 'accounts');
    await t.runAsync(
      () => h.store.saveGroup(const AccountGroup(id: 'g', name: 'Savings', kind: GroupKind.savings, sortOrder: 0)),
    );
    await h.settle(t);
    expect(find.text('Savings'), findsOneWidget, reason: 'the account keeps its own group');
    // The group list offers the account's own group plus new groups of the five types only.
    await h.tap(t, find.text('Savings'));
    await h.settle(t);
    expect(find.widgetWithText(TextButton, 'Savings'), findsOneWidget);
    for (final name in ['Accounts', 'Cash', 'Cards', 'Investments', 'Shared']) {
      expect(find.widgetWithText(TextButton, name), findsOneWidget, reason: name);
    }
    for (final gone in ['Family', 'Debit Card', 'Top-Up/Prepaid', 'Overdrafts', 'Loan', 'Insurance', 'Others']) {
      expect(find.text(gone), findsNothing, reason: gone);
    }
    // Keep the account's own group.
    await h.tap(t, find.widgetWithText(TextButton, 'Savings'));
    await h.settle(t);
    await t.enterText(
      find.byWidgetPredicate((w) => w is TextField && w.decoration?.labelText == 'Name'),
      'Renamed cash',
    );
    await h.tap(t, find.widgetWithText(FilledButton, 'Save'));
    await h.settle(t);
    final cash = h.store.state.accountById['cash']!;
    expect((cash.name, cash.groupId), ('Renamed cash', 'g'));
    expect(h.store.state.groupById['g']!.kind, GroupKind.savings);
    await h.close(t);
  });

  testWidgets('a legacy loan group shows its old label, offers it with the five, and keeps its kind when edited', (
    t,
  ) async {
    final host = MoreTestHost();
    await host.boot(
      t,
      route: 'groups',
      groups: const [AccountGroup(id: 'l', name: 'Home loan', kind: GroupKind.loan, sortOrder: 0)],
    );
    await t.tap(find.bySemanticsLabel('Edit Home loan'));
    await host.settle(t);
    final dialog = find.byType(AlertDialog);
    expect(
      find.descendant(of: dialog, matching: find.text('Loan')),
      findsOneWidget,
      reason: 'old label, not "loan"',
    );
    await t.tap(find.descendant(of: dialog, matching: find.text('Loan')));
    await host.settle(t);
    for (final name in ['Accounts', 'Cash', 'Cards', 'Investments', 'Shared', 'Loan']) {
      expect(find.text(name), findsWidgets, reason: name);
    }
    for (final gone in ['Savings', 'Family', 'Debit Card', 'Insurance', 'Others']) {
      expect(find.text(gone), findsNothing, reason: gone);
    }
    await t.tap(find.text('Loan').last);
    await host.settle(t);
    await t.enterText(find.byType(TextField).first, 'Car loan');
    await t.tap(find.text('Save'));
    await host.settle(t);
    final saved = host.store.state.groups.singleWhere((g) => g.id == 'l');
    expect((saved.name, saved.kind), ('Car loan', GroupKind.loan));
    await host.close(t);
  });
}
