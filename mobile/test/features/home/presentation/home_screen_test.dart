import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/core/theme/theme.dart';
import 'package:orbit/features/goals/domain/goal.dart';
import 'package:orbit/features/home/presentation/home_screen.dart';
import 'package:orbit/shared/ledger/domain/models.dart';

import '../../transactions/money_harness.dart';

const group = AccountGroup(
  id: 'g',
  name: 'Bank',
  kind: GroupKind.bank,
  sortOrder: 0,
);
const ready = GoalsSnapshot(
  loaded: true,
  accounts: [cash, bank],
  groups: [group],
  balances: {'cash': 1000, 'bank': 10000},
  allocations: [
    GoalAllocation(goalId: 'g', accountId: 'cash', amountMinor: 1200),
  ],
);

void main() {
  testWidgets('net worth uses ledger totals and negative balance colour', (
    t,
  ) async {
    for (final type in [TxType.income, TxType.expense]) {
      final h = MoneyHarness();
      await h.boot(
        t,
        'preview',
        preview: const HomeScreen(
          snapshot: GoalsSnapshot(loaded: true),
          ledgerReady: true,
        ),
        data: OrbitData(
          groups: [],
          accounts: [],
          categories: [],
          recurring: [],
          currencies: [],
          txs: [
            Tx(
              id: 'entry',
              type: type,
              date: DateTime.now().millisecondsSinceEpoch,
              accountId: 'cash',
              amount: 12345,
              createdAt: 1,
              updatedAt: 1,
            ),
          ],
        ),
      );
      final net = t.widgetList<Text>(find.byType(Text)).singleWhere((text) => text.style?.fontSize == 28);
      expect(net.data, contains('123.45'));
      expect(
        net.style?.color,
        type == TxType.expense ? MoneyColors.expense : Palette.text,
      );
      expect(net.data!.startsWith('−'), type == TxType.expense);
      await h.close(t);
    }
  });

  test(
    'cash uses eligible accounts, per-account shortfalls and checked sums',
    () {
      final c = homeCash(ready, 'INR');
      expect(
        (c.total, c.reserved, c.unreserved, c.shortfall),
        (11000, 1200, 10000, 200),
      );
      expect(c.shortAccounts, ['Cash']);
      expect(homeCash(ready, 'USD').total, 0);
      final hidden = GoalsSnapshot(
        accounts: [cash.copyWith(hidden: true), bank.copyWith(deleted: true)],
        groups: const [group],
        balances: const {'cash': 1000, 'bank': 10000},
      );
      expect(homeCash(hidden, 'INR').total, 0);
      expect(
        () => homeCash(
          const GoalsSnapshot(
            accounts: [cash, bank],
            groups: [group],
            balances: {'cash': 9223372036854775807, 'bank': 1},
          ),
          'INR',
        ),
        throwsA(isA<Exception>()),
      );
    },
  );

  testWidgets(
    'Home shows reservation shortage and masks every displayed amount',
    (t) async {
      final h = MoneyHarness();
      await h.boot(
        t,
        'preview',
        preview: const HomeScreen(snapshot: ready, ledgerReady: true),
      );
      expect(find.text('Net worth'), findsOneWidget);
      expect(find.text('Reserved for goals'), findsOneWidget);
      expect(find.text('Not reserved'), findsOneWidget);
      expect(find.text('Cash is short'), findsOneWidget);
      expect(find.textContaining('110.00'), findsOneWidget);
      h.hidden.value = true;
      await t.pumpAndSettle();
      // The summary panel keeps its 7 masked amounts; Home cards (e.g. Goals, wave 25) mask their own too.
      bool inCard(Element e) {
        var found = false;
        e.visitAncestorElements((a) {
          final k = a.widget.key;
          if (k is ValueKey && '${k.value}'.startsWith('home.card:')) found = true;
          return !found;
        });
        return found;
      }

      final masks = find.text('••••').evaluate();
      expect(masks.where((e) => !inCard(e)), hasLength(7));
      expect(find.textContaining('₹'), findsNothing, reason: 'every displayed amount, cards included, is masked');
      expect(find.textContaining('110.00'), findsNothing);
      expect(find.textContaining('12.00'), findsNothing);
      await h.close(t);
    },
  );

  testWidgets(
    'Goals error precedes loading; readiness gate and no-reservation state',
    (t) async {
      final variants = [
        (
          const GoalsSnapshot(error: 'private technical details'),
          false,
          'Cash balances are unavailable right now.',
        ),
        (const GoalsSnapshot(), true, 'Loading balances…'),
        (const GoalsSnapshot(loaded: true), false, 'Loading balances…'),
        (const GoalsSnapshot(loaded: true), true, 'Cash in bank accounts'),
      ];
      for (final (snapshot, ledgerReady, expected) in variants) {
        final h = MoneyHarness();
        await h.boot(
          t,
          'preview',
          preview: HomeScreen(snapshot: snapshot, ledgerReady: ledgerReady),
        );
        expect(find.text(expected), findsOneWidget);
        expect(find.text('private technical details'), findsNothing);
        expect(find.text('Reserved for goals'), findsNothing);
        expect(find.text('Not reserved'), findsNothing);
        await h.close(t);
      }
    },
  );

  testWidgets('Home tiles, search and add expense open the expected destinations', (
    t,
  ) async {
    final h = MoneyHarness();
    await h.boot(
      t,
      'preview',
      preview: const HomeScreen(snapshot: ready, ledgerReady: true),
    );
    for (final (detail, destination) in [
      ('Daily, calendar, notes', 'txs'),
      ('Income and spending', 'stats'),
      ('Savings and reserves', 'goals'),
      ('Balances by group', 'accounts'),
      ('To receive and to pay', 'people'),
      ('Your share when you bought', 'personal-spending'),
      ('Holdings at recorded cost', 'investments'),
    ]) {
      await t.ensureVisible(find.text(detail));
      await h.tap(t, find.text(detail));
      await h.settle(t);
      expect(h.nav.current, destination);
      h.nav.key.currentState!.popUntil((r) => r.isFirst);
      unawaited(h.nav.push<void>('preview'));
      await t.pumpAndSettle();
    }
    await h.tap(t, find.byTooltip('Search transactions'));
    await h.settle(t);
    expect(h.nav.current, 'search');
    h.nav.key.currentState!.pop();
    await t.pumpAndSettle();
    await h.tap(t, find.bySemanticsLabel('Add expense'));
    await h.settle(t);
    expect(Uri.parse(h.nav.current).path, 'edit/new');
    expect(Uri.parse(h.nav.current).queryParameters['type'], 'expense');
    await h.close(t);
  });
}
