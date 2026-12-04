import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/core/database/orbit_database.dart' show GoalRow, GoalAllocationRow;

import 'money_harness.dart';

Future<void> reserve(WidgetTester t, MoneyHarness h, int amount) async {
  await t.runAsync(
    () => h.db.transaction(() async {
      await h.db
          .into(h.db.goals)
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
      await h.db
          .into(h.db.goalAllocations)
          .insertOnConflictUpdate(
            GoalAllocationRow(
              goalId: 'goal',
              accountId: 'cash',
              amountMinor: amount,
            ).toCompanion(false),
          );
    }),
  );
  await h.settle(t);
}
