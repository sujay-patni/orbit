import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/core/design_system/charts.dart';
import 'package:orbit/core/design_system/components.dart';
import 'package:orbit/core/preferences/settings.dart';
import 'package:orbit/core/utils/dates.dart';
import 'package:orbit/features/stats/presentation/stats_screen.dart';
import 'package:orbit/shared/ledger/data/ledger_store.dart';
import 'package:orbit/shared/ledger/domain/models.dart';
import 'package:orbit/shared/ledger/domain/money.dart';
import 'package:orbit/shared/ledger/domain/periods.dart';

import '../../transactions/money_harness.dart';

final now = DateTime.now();
Tx tx(
  String id,
  String type,
  int amount, {
  String? category = 'food',
  String? to,
}) => Tx(
  id: id,
  type: type,
  amount: amount,
  accountId: 'cash',
  toAccountId: to,
  categoryId: category,
  date: now.millisecondsSinceEpoch,
  createdAt: 1,
  updatedAt: 1,
  note: id,
);
OrbitData seed(List<Tx> rows) => OrbitData(
  groups: [],
  accounts: [],
  categories: [],
  recurring: [],
  currencies: [],
  txs: rows,
);

void main() {
  testWidgets(
    'Stats ranges and shifts preserve inclusive custom periods and clamped months',
    (t) async {
      final h = MoneyHarness();
      await h.boot(t, 'stats', settings: const Settings(monthStartDay: 25));
      final s = h.store.state;
      final p = StatsPeriod(anchor: LocalDate(2026, 3, 31));
      expect(shiftStatsPeriod(p, -1).anchor, LocalDate(2026, 2, 28));
      expect(
        statsPeriodRange(s, p),
        monthPeriod(YearMonth(2026, 4), s.settings),
      );
      expect(statsLabel(s, p), 'Apr 2026');
      final custom = StatsPeriod(
        kind: StatsPeriod.period,
        anchor: LocalDate(2026, 1, 1),
        customStart: LocalDate(2026, 2, 27),
        customEnd: LocalDate(2026, 3, 1),
      );
      final shifted = shiftStatsPeriod(custom, 1);
      expect(
        (shifted.customStart, shifted.customEnd),
        (LocalDate(2026, 3, 2), LocalDate(2026, 3, 4)),
      );
      expect(statsPeriodRange(s, custom).endExclusive, LocalDate(2026, 3, 2));
      expect(statsLabel(s, custom), '02.27.26 ~ 03.01.26');
      await h.close(t);
    },
  );

  testWidgets(
    'slice basis counts transfer-expense accounts without changing shared flow settings',
    (t) async {
      final h = MoneyHarness();
      await h.boot(
        t,
        'stats',
        data: seed([
          tx('food', TxType.expense, 500),
          tx('refund', TxType.expense, -100),
          tx('transfer', TxType.transfer, 700, to: 'bank'),
        ]),
      );
      await t.runAsync(
        () => h.store.saveAccount(bank.copyWith(transferAsExpense: true)),
      );
      await h.settle(t);
      final slices = statSlices(
        h.store.state,
        h.store.state.txs,
        TxType.expense,
      );
      expect(slices.map((s) => (s.key, s.name, s.amount)), [
        ('acct:bank', 'Bank', 700),
        ('food', 'Food', 400),
      ]);
      expect(chartShares([700, 400, -100]).last, 0);
      await h.close(t);
    },
  );

  testWidgets(
    'Stats type/period return, category route, My share, privacy and root Back',
    (t) async {
      final h = MoneyHarness();
      await h.boot(
        t,
        'stats',
        data: seed([
          tx('Lunch', TxType.expense, 1000),
          tx('Salary', TxType.income, 2000),
        ]),
      );
      await h.tap(t, find.textContaining('Income  '));
      await t.pumpAndSettle();
      expect(
        t.widget<LabelledPie>(find.byType(LabelledPie)).slices.single.$2,
        2000,
      );
      await h.tap(t, find.byTooltip('Choose period'));
      await t.pumpAndSettle();
      await h.tap(t, find.text('Weekly').last);
      await t.pumpAndSettle();
      expect(h.store.statsPeriod.value.kind, StatsPeriod.weekly);
      h.nav.openTab('more');
      await t.pumpAndSettle();
      h.nav.openTab('money');
      await t.pumpAndSettle();
      expect(t.widget<OrbitTabStrip>(find.byType(OrbitTabStrip)).selected, 0);
      h.hidden.value = true;
      await t.pumpAndSettle();
      expect(find.text(money(2000, 'INR')), findsNothing);
      expect(find.text('Amounts hidden'), findsOneWidget);
      final slice = find.byKey(const ValueKey('slice:food'));
      await t.ensureVisible(slice);
      await h.tap(t, slice);
      await t.pumpAndSettle();
      expect(h.nav.current, 'catstats/food/income');
      h.nav.key.currentState!.pop();
      await t.pumpAndSettle();
      await h.tap(t, find.text('My share'));
      await t.pumpAndSettle();
      expect(h.nav.current, 'personal-spending');
      h.nav.key.currentState!.pop();
      await t.pumpAndSettle();
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      expect(h.nav.current, 'txs');
      await h.close(t);
    },
  );

  testWidgets('Stats lists a monthly review row for the month on screen', (
    t,
  ) async {
    final h = MoneyHarness();
    await h.boot(t, 'stats', previous: 'txs');
    final store = h.store;
    store.statsPeriod.value = StatsPeriod(anchor: LocalDate(2026, 3, 10));
    await t.pumpAndSettle();
    final row = find.byKey(const Key('stats-monthly-review'));
    Future<void> revealReview() async {
      final list = find.byKey(const PageStorageKey('money.stats'));
      await t.scrollUntilVisible(
        row,
        120,
        scrollable: find.descendant(of: list, matching: find.byType(Scrollable)),
      );
      await t.pumpAndSettle();
    }

    await revealReview();
    expect(find.text('Monthly review · Mar 2026'), findsOneWidget);
    expect(t.getSize(row).height, greaterThanOrEqualTo(48));
    // Not in the top bar (it squeezed the period label on the phone).
    expect(find.bySemanticsLabel('Monthly review'), findsNothing);
    store.statsPeriod.value = StatsPeriod(
      kind: StatsPeriod.weekly,
      anchor: LocalDate(2026, 3, 10),
    );
    await t.pumpAndSettle();
    expect(row, findsNothing);
    store.statsPeriod.value = StatsPeriod(anchor: LocalDate(2026, 3, 10));
    await t.pumpAndSettle();
    await revealReview();
    await h.tap(t, row);
    await t.pumpAndSettle();
    expect(h.nav.current, 'monthly-review?month=2026-03');
    await h.close(t);
  });

  testWidgets(
    'category subfilter nullable All persists; trends and rows use same basis',
    (t) async {
      final h = MoneyHarness();
      await h.boot(
        t,
        'catstats/food/expense',
        previous: 'stats',
        data: seed([
          tx('Parent', TxType.expense, 1000),
          tx('Child', TxType.expense, 500, category: 'child'),
        ]),
      );
      await t.runAsync(
        () => h.store.saveCategory(
          const Category(
            id: 'child',
            name: 'Snacks',
            type: TxType.expense,
            parentId: 'food',
            sortOrder: 1,
            archived: false,
          ),
        ),
      );
      await h.settle(t);
      await h.tap(t, find.byKey(const ValueKey('sub:child')));
      await t.pumpAndSettle();
      expect(t.widget<LineChart>(find.byType(LineChart)).points.last.$2, 500);
      h.nav.openTab('more');
      await t.pumpAndSettle();
      h.nav.openTab('money');
      await t.pumpAndSettle();
      expect(t.widget<LineChart>(find.byType(LineChart)).points.last.$2, 500);
      await h.tap(t, find.byKey(const ValueKey('sub:all')));
      await t.pumpAndSettle();
      expect(t.widget<LineChart>(find.byType(LineChart)).points.last.$2, 1500);
      h.nav.openTab('more');
      await t.pumpAndSettle();
      h.nav.openTab('money');
      await t.pumpAndSettle();
      expect(t.widget<LineChart>(find.byType(LineChart)).points.last.$2, 1500);
      final line = find.byWidgetPredicate(
        (w) => w is TxRow && w.t.id == 'Child',
      );
      await t.ensureVisible(line);
      await h.tap(t, line);
      await t.pumpAndSettle();
      expect(h.nav.current, 'edit/Child');
      await h.close(t);
    },
  );
}
