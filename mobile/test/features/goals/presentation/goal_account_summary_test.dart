import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/core/database/orbit_dao.dart';
import 'package:orbit/core/database/orbit_database.dart' show GoalRow, GoalAllocationRow;
import 'package:orbit/core/utils/dates.dart';
import 'package:orbit/features/goals/data/goals_repository.dart';
import 'package:orbit/features/goals/presentation/goals_screen.dart';
import 'package:orbit/shared/ledger/data/ledger_store.dart';
import 'package:orbit/shared/ledger/domain/models.dart';

import '../../../support/ledger_fixture.dart';
import '../../more/more_test_host.dart';

const cash = Account(
  id: 'cash',
  name: 'Cash',
  groupId: 'g',
  currency: 'INR',
  hidden: false,
  sortOrder: 0,
);
const group = AccountGroup(
  id: 'g',
  name: 'Cash group',
  kind: GroupKind.cash,
  sortOrder: 0,
);

void main() {
  late MoreTestHost fixture;
  setUp(() => fixture = MoreTestHost());

  Future<void> boot(
    WidgetTester t, {
    bool hidden = false,
    int balance = 10000,
    String accountId = 'cash',
    bool broken = false,
  }) async {
    final now = DateTime.now();
    Tx tx(String id, int value, DateTime date, String account) => Tx(
      id: id,
      type: TxType.income,
      date: date.millisecondsSinceEpoch,
      accountId: account,
      amount: value,
      categoryId: Fx.salary.id,
      createdAt: 1,
      updatedAt: 1,
    );
    await fixture.boot(
      t,
      route: 'summary',
      hidden: hidden,
      accounts: [cash],
      groups: [group],
      categories: const [Fx.food, Fx.salary],
      txs: [
        tx('opening', balance, now, broken ? 'missing' : 'cash'),
        tx('future', 100000, now.add(const Duration(days: 1)), 'cash'),
      ],
      testRoutes: {
        'summary': (context, route) => Scaffold(body: GoalAccountSummary(accountId: accountId)),
      },
    );
    await fixture.settle(t);
  }

  Future<void> reserve(WidgetTester t, int value) async {
    await t.runAsync(
      () => fixture.db.transaction(() async {
        await fixture.db
            .into(fixture.db.goals)
            .insertOnConflictUpdate(
              const GoalRow(
                id: 'goal',
                name: 'Synthetic goal',
                kind: 'saving',
                currency: 'INR',
                targetMinor: 50000,
                dueDate: null,
                nextContributionDate: '2030-01-01',
                archived: 0,
                cycle: 1,
                revision: 0,
                createdAt: 1,
                updatedAt: 1,
              ).toCompanion(false),
            );
        await fixture.db
            .into(fixture.db.goalAllocations)
            .insertOnConflictUpdate(
              GoalAllocationRow(
                goalId: 'goal',
                accountId: 'cash',
                amountMinor: value,
              ).toCompanion(false),
            );
      }),
    );
    await fixture.settle(t);
  }

  Future<void> close(WidgetTester t) async {
    final repository = GoalsRepository.of(fixture.runtime);
    await fixture.close(
      t,
    ); // Removing the widget must stop periodic observation.
    await t.runAsync(repository.dispose);
  }

  testWidgets(
    'summary omits empty and zero reservations, then reacts to actual allocations',
    (t) async {
      await boot(t);
      expect(find.text('Reserved for goals'), findsNothing);
      await reserve(t, 0);
      expect(find.text('Reserved for goals'), findsNothing);
      await reserve(t, 3000);
      expect(find.text('Reserved for goals'), findsOneWidget);
      expect(find.text('₹30.00'), findsOneWidget);
      await close(t);
    },
  );

  testWidgets(
    'summary uses today balances, excludes future income and reports live shortage after spending',
    (t) async {
      await boot(t);
      await reserve(t, 3000);
      fixture.store.statsPeriod.value = StatsPeriod(
        anchor: LocalDate(1999, 1, 1),
      );
      expect(find.text('₹30.00'), findsOneWidget);
      expect(find.textContaining('Shortage'), findsNothing);
      final now = DateTime.now().millisecondsSinceEpoch;
      await t.runAsync(
        () => OrbitDao(fixture.db).upsertTx(
          Tx(
            id: 'spend',
            type: TxType.expense,
            date: now,
            accountId: 'cash',
            amount: 9000,
            categoryId: Fx.food.id,
            createdAt: 1,
            updatedAt: 1,
          ),
        ),
      );
      await fixture.settle(t);
      expect(
        find.text('Shortage: ₹20.00'),
        findsOneWidget,
      );
      // Snapshot loading and command readiness are separate states.
      expect(GoalsRepository.of(fixture.runtime).state.value.loaded, isTrue);
      expect(GoalsRepository.of(fixture.runtime).ready.value, isFalse);
      await close(t);
    },
  );

  testWidgets(
    'summary masks reservations and shortages while keeping labels readable',
    (t) async {
      await boot(t, hidden: true, balance: 0);
      await reserve(t, 3000);
      expect(find.text('••••'), findsOneWidget);
      expect(find.text('Shortage: ••••'), findsOneWidget);
      expect(find.textContaining('₹'), findsNothing);
      await close(t);
    },
  );

  testWidgets(
    'currency mismatch shows the exact review notice and no misleading money rows',
    (t) async {
      await boot(t);
      await reserve(t, 3000);
      // Simulate restored/legacy currency inconsistency, bypassing the normal saver only in this fixture.
      await t.runAsync(
        () => OrbitDao(fixture.db).upsertAccount(cash.copyWith(currency: 'USD')),
      );
      await fixture.settle(t);
      expect(
        find.text(
          'Review the account currency',
        ),
        findsOneWidget,
      );
      expect(find.textContaining('₹'), findsNothing);
      await close(t);
    },
  );

  testWidgets(
    'unavailable balances remain an unloaded error and do not show fake zero funding',
    (t) async {
      await boot(t, broken: true);
      await reserve(t, 3000);
      final snapshot = GoalsRepository.of(fixture.runtime).state.value;
      expect(snapshot.loaded, isFalse);
      expect(snapshot.error, 'Goal balances are unavailable. Retrying…');
      expect(find.text('Reserved for goals'), findsNothing);
      expect(find.textContaining('₹'), findsNothing);
      await close(t);
    },
  );

  testWidgets('summary for a missing account stays absent', (t) async {
    await boot(t, accountId: 'unknown');
    await reserve(t, 3000);
    expect(find.text('Reserved for goals'), findsNothing);
    await close(t);
  });
}
