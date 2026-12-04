import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/core/design_system/display/orbit_list_row.dart';
import 'package:orbit/features/goals/data/goals_repository.dart';
import 'package:orbit/shared/ledger/domain/models.dart';

import '../../transactions/money_goal_fixture.dart';
import '../../transactions/money_harness.dart';

OrbitData seed({bool broken = false}) => OrbitData(
  groups: [],
  accounts: [],
  categories: [],
  currencies: [],
  recurring: [],
  txs: [
    Tx(
      id: 'opening',
      type: TxType.income,
      accountId: broken ? 'missing' : 'cash',
      amount: 10000,
      date: DateTime.now().millisecondsSinceEpoch,
      createdAt: 1,
      updatedAt: 1,
    ),
  ],
);

void main() {
  testWidgets(
    'registered Home reads real Goals reservations and reacts to shortage/privacy',
    (t) async {
      final h = MoneyHarness();
      await h.boot(t, 'home', data: seed());
      await h.settle(t);
      final repo = GoalsRepository.of(h.runtime);
      expect(repo.ready.value, isTrue);
      expect(repo.state.value.loaded, isTrue);
      expect(find.text('Cash in bank accounts'), findsOneWidget);
      await reserve(t, h, 12000);
      expect(find.text('Reserved for goals'), findsOneWidget);
      expect(find.text('Cash is short'), findsOneWidget);
      // The summary's own line (the Goals Home card may also show the reserved total).
      final reservedLine = find.ancestor(of: find.text('Reserved for goals'), matching: find.byType(InkWell)).first;
      expect(find.descendant(of: reservedLine, matching: find.text('₹120.00')), findsOneWidget);
      expect(find.text('₹20.00'), findsOneWidget);
      h.hidden.value = true;
      await t.pumpAndSettle();
      expect(find.text('₹120.00'), findsNothing);
      expect(find.text('₹20.00'), findsNothing);
      h.nav.openTab('more');
      await t.pumpAndSettle();
      h.nav.openTab('home');
      await h.settle(t);
      expect(identical(GoalsRepository.of(h.runtime), repo), isTrue);
      expect(find.text('Reserved for goals'), findsOneWidget);
      await h.close(t);
    },
  );

  testWidgets(
    'real Goals read failure stays unavailable instead of loaded empty Home',
    (t) async {
      final h = MoneyHarness();
      await h.boot(t, 'home', data: seed(broken: true));
      await h.settle(t);
      final repo = GoalsRepository.of(h.runtime);
      expect(repo.ready.value, isTrue);
      expect(repo.state.value.loaded, isFalse);
      expect(repo.state.value.error, isNotNull);
      expect(
        find.text('Cash balances are unavailable right now.'),
        findsOneWidget,
      );
      expect(find.text('Cash in bank accounts'), findsNothing);
      await h.close(t);
    },
  );

  testWidgets(
    'registered Account summary shows real today reservations for historical periods',
    (t) async {
      final h = MoneyHarness();
      await h.boot(t, 'account/cash', previous: 'accounts', data: seed());
      await h.settle(t);
      await reserve(t, h, 3000);
      final summary = find.widgetWithText(OrbitListRow, 'Reserved for goals');
      final reserved = find.descendant(of: summary, matching: find.text('₹30.00'));
      await t.scrollUntilVisible(summary, 150, scrollable: find.byType(Scrollable).first);
      expect(reserved, findsOneWidget);
      final previous = find.bySemanticsLabel('Previous');
      await t.scrollUntilVisible(previous, 150, scrollable: find.byType(Scrollable).first);
      await h.tap(t, previous);
      await t.pumpAndSettle();
      await t.ensureVisible(summary);
      expect(reserved, findsOneWidget);
      h.hidden.value = true;
      await t.pumpAndSettle();
      expect(find.descendant(of: summary, matching: find.text('••••')), findsOneWidget);
      expect(reserved, findsNothing);
      await h.close(t);
    },
  );
}
