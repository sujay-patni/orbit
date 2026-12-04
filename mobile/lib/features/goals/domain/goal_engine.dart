import 'package:orbit/core/utils/checked_math.dart';
import 'package:orbit/core/utils/dates.dart';
import 'package:orbit/core/utils/exact_decimal.dart';
import 'package:orbit/core/utils/preconditions.dart';
import 'package:orbit/features/goals/domain/goal.dart';
import 'package:orbit/shared/ledger/domain/models.dart';

/// Goal funding, validation and contribution plans.
abstract final class GoalEngine {
  static int sum(Iterable<int> amounts) => amounts.fold(0, addExact);

  static bool eligible(
    Account account,
    List<AccountGroup> groups,
    String currency,
  ) =>
      !account.deleted &&
      !account.hidden &&
      !account.isCard &&
      account.currency == currency &&
      groups.any(
        (g) =>
            g.id == account.groupId &&
            const {
              GroupKind.cash,
              GroupKind.bank,
              GroupKind.savings,
              GroupKind.wallet,
            }.contains(g.kind),
      );

  static Funding funding(int balance, int reserved) {
    require(reserved >= 0, 'Failed requirement.');
    final backing = balance < 0 ? 0 : balance;
    final unreserved = backing - reserved;
    final shortfall = reserved - backing;
    return Funding(
      reserved,
      unreserved < 0 ? 0 : unreserved,
      shortfall < 0 ? 0 : shortfall,
    );
  }

  /// Fresh state is supplied inside the transaction. Decreases remain possible during a shortfall.
  static void validateAllocations(
    Goal goal,
    Map<String, int> proposed,
    GoalsSnapshot snapshot,
  ) {
    require(!goal.archived, 'Reopen the goal before reserving money.');
    require(
      proposed.values.every((v) => v >= 0),
      'Reservations cannot be negative.',
    );
    sum(proposed.values);
    final previous = {
      for (final a in snapshot.allocations.where((a) => a.goalId == goal.id)) a.accountId: a.amountMinor,
    };
    // F6: money waiting for a card payment stays reserved until the hold is released.
    final holds = <String, int>{};
    for (final l in snapshot.links.where(
      (l) => l.goalId == goal.id && l.holdMinor > 0,
    )) {
      holds[l.holdAccountId!] = addExact(
        holds[l.holdAccountId!] ?? 0,
        l.holdMinor,
      );
    }
    for (final MapEntry(key: accountId, value: held) in holds.entries) {
      require(
        (proposed[accountId] ?? 0) >= held,
        'Part of this reservation is waiting for a card payment. Release the card hold before reducing it.',
      );
    }
    for (final MapEntry(key: accountId, value: amount) in proposed.entries) {
      if (amount <= (previous[accountId] ?? 0)) continue;
      final account = snapshot.accounts.where((a) => a.id == accountId).firstOrNull;
      if (account == null) {
        throw RuleViolation('The account is no longer available.');
      }
      require(
        eligible(account, snapshot.groups, goal.currency),
        'Choose a visible cash, bank, savings or wallet account in ${goal.currency}.',
      );
      require(
        snapshot.allocations
            .where((a) => a.accountId == accountId)
            .every(
              (allocation) =>
                  snapshot.goals.where((g) => g.id == allocation.goalId).firstOrNull?.currency == account.currency,
            ),
        'Existing reservations in this account need currency review. Release them before adding money.',
      );
      final reservedElsewhere = sum(
        snapshot.allocations.where((a) => a.accountId == accountId && a.goalId != goal.id).map((a) => a.amountMinor),
      );
      final balance = snapshot.balances[accountId] ?? 0;
      final capacity = (balance < 0 ? 0 : balance) - reservedElsewhere;
      require(
        amount <= capacity,
        'There is not enough unreserved money in ${account.name}. Release another reservation or reduce this amount.',
      );
    }
  }

  static void validate(Goal goal) {
    final nameLength = goal.name.trim().length;
    require(
      goal.id.trim().isNotEmpty && nameLength >= 1 && nameLength <= 80,
      'Use a goal name of 1–80 characters.',
    );
    require(Goal.kinds.contains(goal.kind), 'Choose a goal type.');
    require(
      RegExp(r'^[A-Z]{3}$').hasMatch(goal.currency),
      'Choose a supported currency code.',
    );
    require(goal.targetMinor > 0, 'Enter a positive target.');
    require(
      goal.cycle > 0 && goal.revision >= 0 && goal.createdAt >= 0 && goal.updatedAt >= goal.createdAt,
      'Invalid goal history.',
    );
    LocalDate.parse(goal.nextContributionDate);
    if (goal.dueDate != null) LocalDate.parse(goal.dueDate!);
  }

  /// Exact input; reject fractional minor units and overflow rather than rounding/wrapping user entries.
  static int? parseAmount(String text, {bool allowZero = false}) {
    try {
      final amount = ExactDecimal.parse(text.trim().replaceAll(',', ''))
          .movePointRight(2)
          .setScale(0, Rounding.unnecessary)
          .toIntExact();
      return amount > 0 || (allowZero && amount == 0) ? amount : null;
    } catch (_) {
      return null;
    }
  }

  static String input(int amount) => ExactDecimal.of(BigInt.from(amount), 2).stripTrailingZeros().toPlainString();

  static Contribution contribution(
    int target,
    int reserved,
    LocalDate start,
    LocalDate? due,
    LocalDate today,
  ) {
    require(target > 0 && reserved >= 0, 'Failed requirement.');
    final remaining = target - reserved < 0 ? 0 : target - reserved;
    if (remaining == 0) {
      return const Contribution(0, 0, null, 'Target reserved — check backing');
    }
    if (due == null) return Contribution(remaining, 0, null, 'No target date');
    if (due.isBefore(today)) {
      return Contribution(remaining, 0, null, 'Past target date');
    }
    // Jump by month from the original anchor; never drift Jan 31 → Feb 28 → Mar 28.
    var offset = _monthsBetween(start, today);
    if (offset < 0) offset = 0;
    var first = start.plusMonths(offset);
    if (first.isBefore(today)) {
      offset++;
      first = start.plusMonths(offset);
    }
    if (first.isAfter(due)) {
      return Contribution(
        remaining,
        0,
        null,
        'No contribution dates before target',
      );
    }
    var last = _monthsBetween(start, due);
    if (start.plusMonths(last).isAfter(due)) last--;
    final count = last - offset + 1;
    final monthly = remaining ~/ count + (remaining % count == 0 ? 0 : 1);
    return Contribution(
      remaining,
      count,
      monthly,
      '$count monthly contribution dates',
      first,
    );
  }

  /// ChronoUnit.MONTHS.between of the two dates' first days.
  static int _monthsBetween(LocalDate a, LocalDate b) => (b.year * 12 + b.month) - (a.year * 12 + a.month);
}

class Funding {
  const Funding(this.reserved, this.unreserved, this.shortfall);
  final int reserved, unreserved, shortfall;
  @override
  bool operator ==(Object other) =>
      other is Funding && other.reserved == reserved && other.unreserved == unreserved && other.shortfall == shortfall;
  @override
  int get hashCode => Object.hash(reserved, unreserved, shortfall);
}

class Contribution {
  const Contribution(
    this.remaining,
    this.count,
    this.monthly,
    this.label, [
    this.first,
  ]);
  final int remaining, count;
  final int? monthly;
  final String label;
  final LocalDate? first;
}
