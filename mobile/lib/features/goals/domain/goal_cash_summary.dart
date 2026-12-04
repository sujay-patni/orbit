import 'package:orbit/core/utils/checked_math.dart';
import 'package:orbit/features/goals/domain/goal.dart';
import 'package:orbit/features/goals/domain/goal_engine.dart';

/// Calculate a shortfall per account without offsetting it against spare cash in other accounts.
class HomeCash {
  const HomeCash(
    this.total,
    this.reserved,
    this.unreserved,
    this.shortfall,
    this.shortAccounts,
  );
  final int total, reserved, unreserved, shortfall;
  final List<String> shortAccounts;
}

HomeCash homeCash(GoalsSnapshot snapshot, String currency) {
  var total = 0, reserved = 0, unreserved = 0, shortfall = 0;
  final shortAccounts = <String>[];
  for (final a in snapshot.accounts.where(
    (a) => GoalEngine.eligible(a, snapshot.groups, currency),
  )) {
    final balance = snapshot.balances[a.id] ?? 0;
    final held = GoalEngine.sum(
      snapshot.allocations.where((r) => r.accountId == a.id).map((r) => r.amountMinor),
    );
    final funding = GoalEngine.funding(balance, held);
    total = addExact(total, balance);
    reserved = addExact(reserved, held);
    unreserved = addExact(unreserved, funding.unreserved);
    shortfall = addExact(shortfall, funding.shortfall);
    if (funding.shortfall > 0) shortAccounts.add(a.name);
  }
  return HomeCash(total, reserved, unreserved, shortfall, shortAccounts);
}
