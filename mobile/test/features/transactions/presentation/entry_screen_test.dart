import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/core/utils/dates.dart';
import 'package:orbit/features/rules/data/rule_store.dart';
import 'package:orbit/features/rules/domain/categorisation_rule.dart';
import 'package:orbit/features/transactions/presentation/entry/panels/entry_pickers.dart';
import 'package:orbit/shared/ledger/data/ledger_store.dart';
import 'package:orbit/shared/ledger/domain/entry_write_request.dart';
import 'package:orbit/shared/ledger/domain/models.dart';

import '../money_harness.dart';

final day = DateTime(2026, 11, 3, 9, 30);
Tx tx(
  String id,
  int amount, {
  String type = TxType.expense,
  String account = 'cash',
  String? to,
  String? category = 'food',
  String? feeId,
}) => Tx(
  id: id,
  type: type,
  date: day.millisecondsSinceEpoch,
  accountId: account,
  toAccountId: to,
  categoryId: type == TxType.transfer ? null : category,
  amount: amount,
  feeId: feeId,
  note: id,
  createdAt: 1,
  updatedAt: 1,
);
OrbitData seed({
  List<Tx> txs = const [],
  List<Bookmark> bookmarks = const [],
}) => OrbitData(
  groups: [],
  accounts: [],
  categories: [],
  currencies: [],
  recurring: [],
  txs: txs,
  bookmarks: bookmarks,
);

class _Refuse extends LedgerGuards {
  @override
  Future<String?> entryIssue(EntryWriteRequest request) async => 'Shared expense is settled; edit it from People.';
}

Future<void> tapText(WidgetTester t, MoneyHarness h, String text) async {
  await t.ensureVisible(find.text(text).last);
  await t.pump();
  await h.tap(t, find.text(text).last);
  await h.settle(t);
}

Future<void> keys(WidgetTester t, MoneyHarness h, String sequence) async {
  for (final k in sequence.split(' ')) {
    final key = find
        .descendant(
          of: find.byType(AmountPad),
          matching: k == '⌫' ? find.byIcon(Icons.backspace_outlined) : find.text(k),
        )
        .last;
    await t.ensureVisible(key);
    await t.pump();
    await h.tap(t, key);
    await t.pump();
  }
  await h.settle(t);
}

Future<void> pickAccount(WidgetTester t, MoneyHarness h, String name) async {
  await h.tap(
    t,
    find.descendant(of: find.byType(AccountPanel), matching: find.text(name)).last,
  );
  await h.settle(t);
}

/// Taps a form button, then waits for the store write without settling on the busy spinner.
Future<void> press(WidgetTester t, MoneyHarness h, Finder button) async {
  await t.ensureVisible(button);
  await t.pump();
  await h.tap(t, button);
  for (var i = 0; i < 100; i++) {
    await t.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 10)),
    );
    await t.pump();
    if (find.byType(CircularProgressIndicator).evaluate().isEmpty) break;
  }
  await h.settle(t);
}

Future<void> save(WidgetTester t, MoneyHarness h) => press(t, h, find.widgetWithText(FilledButton, 'Save'));
Future<void> continueEntry(WidgetTester t, MoneyHarness h) =>
    press(t, h, find.widgetWithText(OutlinedButton, 'Continue'));

Finder get noteField => find.byWidgetPredicate(
  (w) => w is TextField && w.decoration?.semanticCounterText == 'Note',
);

void main() {
  testWidgets(
    'new expense flows account → category → amount and saves once through the store',
    (t) async {
      final h = MoneyHarness();
      await h.boot(t, 'edit/new', previous: 'txs');
      expect(
        find.byType(AccountPanel),
        findsOneWidget,
        reason: 'the Account picker opens first',
      );
      await pickAccount(t, h, 'Cash');
      expect(find.byType(CategoryPanel), findsOneWidget);
      await tapText(t, h, 'Food');
      expect(find.byType(AmountPad), findsOneWidget);
      await keys(t, h, '1 2 . 5 Done');
      expect(find.byType(AmountPad), findsNothing);
      await t.enterText(noteField, 'Lunch');
      await t.pump();
      await save(t, h);
      expect(h.nav.current, 'txs');
      final saved = h.store.state.txs.single;
      expect(
        (
          saved.type,
          saved.accountId,
          saved.categoryId,
          saved.amount,
          saved.note,
        ),
        (TxType.expense, 'cash', 'food', 1250, 'Lunch'),
      );
      await h.close(t);
    },
  );

  testWidgets(
    'validation keeps the draft; Continue saves and starts the next',
    (t) async {
      final h = MoneyHarness();
      await h.boot(t, 'edit/new?type=income', previous: 'txs', categories: const [food, salary]);
      expect(find.text('Income'), findsWidgets);
      await pickAccount(t, h, 'Bank');
      await tapText(t, h, 'Salary');
      await h.tap(t, find.byTooltip('Close').last);
      await h.settle(t);
      await save(t, h);
      expect(find.text('Enter an amount above zero.'), findsOneWidget);
      expect(find.byType(AmountPad), findsOneWidget);
      await keys(t, h, '5 0 0 Done');
      await continueEntry(t, h);
      expect(find.text('Saved ₹500.00'), findsOneWidget);
      expect(h.nav.current, 'edit/new?type=income');
      expect(
        find.byType(AmountPad),
        findsOneWidget,
        reason: 'next entry starts at Amount',
      );
      await keys(t, h, '7 Done');
      await continueEntry(t, h);
      final rows = h.store.state.txs;
      expect(rows.map((r) => (r.type, r.accountId, r.amount)).toSet(), {
        (TxType.income, 'bank', 50000),
        (TxType.income, 'bank', 700),
      });
      expect(
        rows.map((r) => r.id).toSet(),
        hasLength(2),
        reason: 'fresh draft id',
      );
      await h.close(t);
    },
  );

  testWidgets(
    'existing entry opens read-only; edit, discard and save keep its id',
    (t) async {
      final h = MoneyHarness();
      await h.boot(
        t,
        'edit/coffee',
        previous: 'txs',
        data: seed(txs: [tx('coffee', 450)]),
      );
      expect(find.text('Delete'), findsOneWidget);
      expect(find.text('Copy'), findsOneWidget);
      expect(find.text('Bookmark'), findsOneWidget);
      expect(find.text('₹ 4.50'), findsOneWidget);
      expect(find.text('03/11/2026 (Tue)'), findsOneWidget);
      await tapText(t, h, 'Amount');
      await keys(t, h, '9 Done');
      await h.tap(t, find.byTooltip('Cancel changes'));
      await h.settle(t);
      expect(find.text('Discard changes?'), findsOneWidget);
      await tapText(t, h, 'Discard');
      expect(find.text('₹ 4.50'), findsOneWidget);
      expect(find.text('Delete'), findsOneWidget);
      await tapText(t, h, 'Amount');
      await keys(t, h, '9 Done');
      await save(t, h);
      expect(h.nav.current, 'txs');
      final row = h.store.state.txs.single;
      expect(
        (row.id, row.amount, row.date),
        ('coffee', 900, day.millisecondsSinceEpoch),
      );
      await h.close(t);
    },
  );

  for (final field in ['Amount', 'Fees']) {
    for (final (name, initial, firstKey, firstResult) in [
      ('A clears a saved amount', 125000, '⌫', ''),
      ('B replaces a saved decimal', 1250, '5', '5'),
      ('C edits one digit at a time and rearms on reopen', 1250, '⌫', ''),
    ]) {
      testWidgets('edit $field: $name', (t) async {
        final h = MoneyHarness();
        await h.boot(
          t,
          'edit/transfer',
          previous: 'txs',
          data: seed(
            txs: [
              tx('transfer', initial, type: TxType.transfer, to: 'bank', feeId: 'pair'),
              tx('fee', initial, feeId: 'pair'),
            ],
          ),
        );
        await tapText(t, h, field);
        String expression() => t.widget<AmountPad>(find.byType(AmountPad)).controller.text;

        expect(expression(), initial == 1250 ? '12.50' : '1250');
        await keys(t, h, firstKey);
        expect(expression(), firstResult);
        if (name.startsWith('C')) {
          await keys(t, h, '7 3 ⌫');
          expect(expression(), '7');
          final close = find.descendant(
            of: find.byType(AmountPad),
            matching: find.byTooltip('Close'),
          );
          await h.tap(t, close);
          await h.settle(t);
          await tapText(t, h, field);
          expect(expression(), '7');
          await keys(t, h, '⌫');
          expect(expression(), '');
        }
        await h.close(t);
      });
    }
  }

  testWidgets('transfer with fee writes the transfer and its linked fee', (
    t,
  ) async {
    final h = MoneyHarness();
    await h.boot(t, 'edit/new', previous: 'txs');
    await h.tap(t, find.byTooltip('Close').last);
    await h.settle(t);
    await tapText(t, h, 'Transfer');
    await tapText(t, h, 'From');
    await pickAccount(t, h, 'Cash');
    expect(find.text('To'), findsWidgets);
    await pickAccount(t, h, 'Bank');
    await keys(t, h, '1 0 0 Done');
    await tapText(t, h, 'Fees');
    await keys(t, h, '5 Done');
    expect(find.text('₹ 5.00'), findsOneWidget);
    await save(t, h);
    final rows = h.store.state.txs;
    final transfer = rows.singleWhere((r) => r.type == TxType.transfer);
    final fee = rows.singleWhere((r) => r.type == TxType.expense);
    expect(
      (transfer.accountId, transfer.toAccountId, transfer.amount),
      ('cash', 'bank', 10000),
    );
    expect((fee.accountId, fee.amount, fee.note), ('cash', 500, 'Fees'));
    expect(transfer.feeId, isNotNull);
    expect(fee.feeId, transfer.feeId, reason: 'linked fee');
    await h.close(t);
  });

  testWidgets(
    'presets: copy uses today, copyd keeps date, acct and day set fields',
    (t) async {
      final h = MoneyHarness();
      await h.boot(
        t,
        'edit/new?preset=copy:coffee',
        previous: 'txs',
        data: seed(txs: [tx('coffee', 450)]),
      );
      expect(find.text('₹ 4.50'), findsOneWidget);
      expect(find.text('Food'), findsOneWidget);
      expect(
        find.byType(AccountPanel),
        findsNothing,
        reason: 'templated drafts open no picker',
      );
      await save(t, h);
      final copy = h.store.state.txs.singleWhere((r) => r.id != 'coffee');
      expect(LocalDate.fromEpochMs(copy.date), LocalDate.today());
      unawaited(h.nav.push<void>('edit/new?preset=copyd:coffee'));
      await h.settle(t);
      await save(t, h);
      expect(
        h.store.state.txs.where((r) => r.date == day.millisecondsSinceEpoch),
        hasLength(2),
      );
      unawaited(h.nav.push<void>('edit/new?preset=acct:bank'));
      await h.settle(t);
      expect(find.text('Bank'), findsWidgets);
      // F9 L9: the account is filled, so the form opens on the category.
      expect(find.byType(CategoryPanel), findsOneWidget);
      expect(find.byType(AccountPanel), findsNothing);
      await t.binding.handlePopRoute(); // close the picker
      await h.settle(t);
      await t.binding.handlePopRoute(); // leave the unchanged draft
      await h.settle(t);
      final epochDay = LocalDate(2026, 10, 9).epochDay;
      unawaited(h.nav.push<void>('edit/new?preset=day:$epochDay'));
      await h.settle(t);
      expect(find.text('09/10/2026 (Fri)'), findsOneWidget);
      await h.close(t);
    },
  );

  testWidgets(
    'bookmark preset fills the draft; Bookmark action saves a template',
    (t) async {
      final h = MoneyHarness();
      const mark = Bookmark(
        id: 'bm1',
        type: TxType.expense,
        accountId: 'cash',
        amount: 12345,
        categoryId: 'food',
        note: 'Groceries',
        sortOrder: 1,
      );
      await h.boot(
        t,
        'edit/new?preset=bm:bm1',
        previous: 'txs',
        data: seed(bookmarks: [mark]),
      );
      expect(find.text('₹ 123.45'), findsOneWidget);
      expect(t.widget<TextField>(noteField).controller!.text, 'Groceries');
      await save(t, h);
      final saved = h.store.state.txs.single;
      unawaited(h.nav.push<void>('edit/${saved.id}'));
      await h.settle(t);
      await tapText(t, h, 'Bookmark');
      expect(find.text('Added to bookmarks'), findsOneWidget);
      expect(h.store.state.bookmarks, hasLength(2));
      await h.close(t);
    },
  );

  testWidgets(
    'repeat and installment requests create a repeat or monthly parts',
    (t) async {
      final h = MoneyHarness();
      await h.boot(
        t,
        'edit/new?preset=copy:coffee',
        previous: 'txs',
        data: seed(txs: [tx('coffee', 900)]),
      );
      await h.tap(t, find.bySemanticsLabel('Repeat or installment'));
      await h.settle(t);
      await tapText(t, h, 'Repeat');
      expect(find.text('Every Month'), findsOneWidget);
      await tapText(t, h, 'Every Month');
      await save(t, h);
      expect(h.store.state.recurring.single.frequency, Frequency.monthly);
      unawaited(h.nav.push<void>('edit/new?preset=copy:coffee'));
      await h.settle(t);
      await h.tap(t, find.bySemanticsLabel('Repeat or installment'));
      await h.settle(t);
      await tapText(t, h, 'Installment');
      await t.enterText(find.byType(TextField).last, '3');
      await tapText(t, h, 'Save');
      expect(find.text('3 months'), findsOneWidget, reason: 'the 0.5 caption under the repeat icon');
      await save(t, h);
      final parts = h.store.state.txs.where((r) => r.splitTotal == 3).toList();
      expect(parts, hasLength(3));
      expect(parts.fold<int>(0, (a, r) => a + r.amount), 900);
      await h.close(t);
    },
  );

  testWidgets('guard refusal keeps the draft and writes nothing', (t) async {
    final h = MoneyHarness();
    await h.boot(
      t,
      'edit/coffee',
      previous: 'txs',
      data: seed(txs: [tx('coffee', 450)]),
      guards: _Refuse(),
    );
    await tapText(t, h, 'Amount');
    await keys(t, h, '9 Done');
    await save(t, h);
    expect(
      find.text('Shared expense is settled; edit it from People.'),
      findsOneWidget,
    );
    expect(h.nav.current, 'edit/coffee');
    expect(find.text('₹ 9.00'), findsOneWidget);
    expect(h.store.state.txs.single.amount, 450);
    await h.close(t);
  });

  testWidgets('dataset replacement detaches the draft and clears references', (
    t,
  ) async {
    final h = MoneyHarness();
    await h.boot(
      t,
      'edit/coffee',
      previous: 'txs',
      data: seed(txs: [tx('coffee', 450)]),
    );
    h.runtime.datasetGeneration.value++;
    await h.settle(t);
    expect(
      find.text(
        'Your data was replaced. Review this entry and choose its accounts and category again.',
      ),
      findsOneWidget,
    );
    expect(find.byType(AccountPanel), findsOneWidget);
    expect(find.text('Delete'), findsNothing, reason: 'now a new draft');
    await h.close(t);
  });

  testWidgets('draft survives tab return; Back leaves without asking (F9 L8)', (
    t,
  ) async {
    final h = MoneyHarness();
    await h.boot(t, 'edit/new', previous: 'txs');
    await pickAccount(t, h, 'Cash');
    await tapText(t, h, 'Food');
    await keys(t, h, '4 2 Done');
    await t.enterText(noteField, 'Kept');
    await t.pump();
    h.nav.openTab('more');
    await t.pumpAndSettle();
    h.nav.openTab('money');
    await h.settle(t);
    expect(find.text('₹ 42.00'), findsOneWidget);
    expect(t.widget<TextField>(noteField).controller!.text, 'Kept');
    await t.binding.handlePopRoute();
    await h.settle(t);
    expect(find.text('Discard changes?'), findsNothing);
    expect(h.nav.current, 'txs');
    expect(h.store.state.txs, isEmpty);
    await h.close(t);
  });

  testWidgets('a new entry from an account opens on the category (F9 L9)', (
    t,
  ) async {
    final h = MoneyHarness();
    await h.boot(t, 'edit/new?preset=acct:cash', previous: 'txs');
    expect(find.byType(CategoryPanel), findsOneWidget);
    expect(find.byType(AccountPanel), findsNothing);
    await tapText(t, h, 'Food');
    expect(find.byType(AmountPad), findsOneWidget);
    await h.close(t);
  });

  testWidgets('a plain new entry still opens on the account (F9 L9)', (
    t,
  ) async {
    final h = MoneyHarness();
    await h.boot(t, 'edit/new', previous: 'txs');
    expect(find.byType(AccountPanel), findsOneWidget);
    await h.close(t);
  });

  testWidgets(
    'categorisation rule fills an open category and Dismiss reverts it',
    (t) async {
      final h = MoneyHarness();
      await h.boot(t, 'edit/new', previous: 'txs');
      await t.runAsync(
        () =>
            RuleStore(
              h.runtime,
              expectedDatasetGeneration: h.runtime.datasetGeneration.value,
            ).save(
              const CategorisationRule(
                id: 'r',
                name: 'Coffee rule',
                enabled: true,
                conditions: RuleConditions(type: 'expense', text: 'coffee'),
                actions: RuleActions(categoryId: 'food'),
              ),
              null,
            ),
      );
      await h.settle(t);
      await h.tap(t, find.byTooltip('Close').last);
      await h.settle(t);
      await t.enterText(noteField, 'Coffee beans');
      await t.pump();
      await h.settle(t);
      expect(find.text('From rule: Coffee rule'), findsOneWidget);
      expect(find.text('Food'), findsOneWidget);
      await tapText(t, h, 'Dismiss');
      expect(find.text('From rule: Coffee rule'), findsNothing);
      expect(find.text('Food'), findsNothing);
      await h.close(t);
    },
  );

  testWidgets('editor reveals amounts but Continue feedback stays private', (
    t,
  ) async {
    final h = MoneyHarness();
    h.hidden.value = true;
    await h.boot(
      t,
      'edit/new?preset=copy:coffee',
      previous: 'txs',
      data: seed(txs: [tx('coffee', 450)]),
    );
    expect(find.text('₹ 4.50'), findsOneWidget);
    await continueEntry(t, h);
    expect(find.text('Saved'), findsOneWidget);
    expect(find.textContaining('Saved ₹'), findsNothing);
    await h.close(t);
  });

  testWidgets('editor, pickers and keypad fit 360dp at 3x text', (t) async {
    t.view.physicalSize = const Size(360, 640);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    final h = MoneyHarness();
    await h.boot(
      t,
      'edit/new',
      previous: 'txs',
      data: seed(txs: [tx('coffee', 450)]),
      textScale: 3,
    );
    await pickAccount(t, h, 'Cash');
    await tapText(t, h, 'Food');
    expect(find.byType(AmountPad), findsOneWidget);
    await keys(t, h, '1 2 Done');
    await tapText(t, h, 'Transfer');
    unawaited(h.nav.push<void>('edit/coffee'));
    await h.settle(t);
    expect(find.text('Delete'), findsOneWidget);
    expect(t.takeException(), isNull);
    await h.close(t);
  });
}
