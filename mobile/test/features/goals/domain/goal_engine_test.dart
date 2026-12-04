// Ported from app/src/test/java/app/orbit/goals/GoalEngineTest.kt.
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/core/utils/checked_math.dart';
import 'package:orbit/core/utils/dates.dart';
import 'package:orbit/core/utils/preconditions.dart';
import 'package:orbit/features/goals/domain/goal.dart';
import 'package:orbit/features/goals/domain/goal_engine.dart';
import 'package:orbit/shared/ledger/domain/models.dart';

const maxLong = 9223372036854775807;
const minLong = -9223372036854775808;

void main() {
  final today = LocalDate(2026, 10, 30);
  Goal goal([String id = 'g']) => Goal(
    id: id,
    name: 'Emergency',
    kind: Goal.saving,
    currency: 'INR',
    targetMinor: 2000000,
    dueDate: null,
    nextContributionDate: today.toString(),
    createdAt: 1,
    updatedAt: 1,
  );
  const group = AccountGroup(id: 'bank', name: 'Bank', kind: GroupKind.bank, sortOrder: 0);
  const account = Account(
    id: 'a',
    name: 'Synthetic account',
    groupId: 'bank',
    currency: 'INR',
    hidden: false,
    sortOrder: 0,
  );
  void fails(void Function() action) => expect(action, throwsA(isA<RuleViolation>()));

  test('capacity is shared and shortfall never wraps', () {
    final s = GoalsSnapshot(
      goals: [goal(), goal('other')],
      allocations: const [GoalAllocation(goalId: 'other', accountId: 'a', amountMinor: 3000000)],
      accounts: const [account],
      groups: const [group],
      balances: const {'a': 5000000},
    );
    GoalEngine.validateAllocations(goal(), {'a': 2000000}, s);
    fails(() => GoalEngine.validateAllocations(goal(), {'a': 2000001}, s));
    expect(GoalEngine.funding(5000000, 3000000), const Funding(3000000, 2000000, 0));
    expect(GoalEngine.funding(minLong, maxLong), const Funding(maxLong, 0, maxLong));
  });

  test('changed account currency blocks increases until old reservations are released', () {
    final oldGoal = goal('old').copyWith(currency: 'USD');
    final s = GoalsSnapshot(
      goals: [goal(), oldGoal],
      allocations: const [GoalAllocation(goalId: 'old', accountId: 'a', amountMinor: 100)],
      accounts: const [account],
      groups: const [group],
      balances: const {'a': 50000},
    );
    fails(() => GoalEngine.validateAllocations(goal(), {'a': 100}, s));
    GoalEngine.validateAllocations(oldGoal, {}, s);
  });

  test('releases and unchanged reservations remain possible during shortfall', () {
    const allocations = [
      GoalAllocation(goalId: 'g', accountId: 'a', amountMinor: 200),
      GoalAllocation(goalId: 'other', accountId: 'a', amountMinor: 100),
    ];
    const s = GoalsSnapshot(allocations: allocations, balances: {'a': 50});
    GoalEngine.validateAllocations(goal(), {'a': 200}, s);
    GoalEngine.validateAllocations(goal(), {'a': 1}, s);
    GoalEngine.validateAllocations(goal(), {}, s);
    fails(
      () => GoalEngine.validateAllocations(goal(), {
        'a': 201,
      }, const GoalsSnapshot(allocations: allocations, balances: {'a': 50}, accounts: [account], groups: [group])),
    );
  });

  test('eligibility rejects credit, investment, hidden, deleted and currency mismatch', () {
    expect(GoalEngine.eligible(account, [group], 'INR'), isTrue);
    expect(GoalEngine.eligible(account.copyWith(hidden: true), [group], 'INR'), isFalse);
    expect(GoalEngine.eligible(account.copyWith(deleted: true), [group], 'INR'), isFalse);
    expect(GoalEngine.eligible(account.copyWith(paymentDay: 10), [group], 'INR'), isFalse);
    expect(GoalEngine.eligible(account, [group.copyWith(kind: GroupKind.investment)], 'INR'), isFalse);
    expect(GoalEngine.eligible(account, [group], 'USD'), isFalse);
  });

  test('contribution dates retain the anchor and round up exactly', () {
    final start = LocalDate(2027, 1, 31);
    final c = GoalEngine.contribution(10000, 0, start, LocalDate(2027, 3, 31), start);
    expect(c.count, 3);
    expect(c.monthly, 3334);
    final march = GoalEngine.contribution(10000, 0, start, LocalDate(2027, 3, 31), LocalDate(2027, 3, 1));
    expect(march.first, LocalDate(2027, 3, 31));
    expect(march.count, 1);
    expect(
      GoalEngine.contribution(100, 0, LocalDate(2028, 1, 31), LocalDate(2028, 3, 31), LocalDate(2028, 2, 1)).first,
      LocalDate(2028, 2, 29),
    );
    expect(GoalEngine.contribution(maxLong, 0, today, today, today).monthly, maxLong);
  });

  test('contribution states and expired dates are explicit', () {
    expect(GoalEngine.contribution(100, 100, today, today, today).monthly, isNull);
    expect(GoalEngine.contribution(100, 0, today, null, today).label, 'No target date');
    expect(GoalEngine.contribution(100, 0, today, today.minusDays(1), today).label, 'Past target date');
    expect(GoalEngine.contribution(100, 0, today, today, today).count, 1);
    expect(GoalEngine.contribution(100, 0, today.plusDays(1), today, today).count, 0);
  });

  test('input rejects overflow, negative and sub-paise', () {
    expect(GoalEngine.parseAmount('1,234.50'), 123450);
    expect(GoalEngine.parseAmount('0', allowZero: true), 0);
    expect(GoalEngine.parseAmount('-1', allowZero: true), isNull);
    expect(GoalEngine.parseAmount('0'), isNull);
    expect(GoalEngine.parseAmount('1.001'), isNull);
    expect(GoalEngine.parseAmount('9223372036854775808'), isNull);
    expect(() => GoalEngine.sum([maxLong, 1]), throwsA(isA<OverflowError>()));
    expect(GoalEngine.input(maxLong), '92233720368547758.07');
  });
}
