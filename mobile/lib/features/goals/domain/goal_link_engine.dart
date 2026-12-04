import 'package:orbit/core/utils/checked_math.dart';
import 'package:orbit/core/utils/dates.dart';
import 'package:orbit/core/utils/preconditions.dart';
import 'package:orbit/features/goals/domain/goal.dart';
import 'package:orbit/features/goals/domain/goal_engine.dart';
import 'package:orbit/shared/ledger/domain/models.dart';

/// Goal-linked spending (F6, Orbit 0.5): pure rules for progress, linking entries to goals, card holds,
/// refunds and purchase suggestions. Nothing here writes; [GoalsRepository] applies the result inside one
/// transaction. Linking never creates or changes a money entry.
abstract final class GoalLinkEngine {
  // ---- Figures ----

  /// Reservation per account for [goalId] (what `goal_allocations` holds, card holds included).
  static Map<String, int> allocated(GoalsSnapshot s, String goalId) => {
    for (final a in s.allocations.where((a) => a.goalId == goalId)) a.accountId: a.amountMinor,
  };

  /// Amount per account held as "waiting for card payment" for [goalId], over every cycle.
  static Map<String, int> held(GoalsSnapshot s, String goalId) {
    final out = <String, int>{};
    for (final l in s.links.where(
      (l) => l.goalId == goalId && l.holdMinor > 0,
    )) {
      out[l.holdAccountId!] = addExact(out[l.holdAccountId!] ?? 0, l.holdMinor);
    }
    return out;
  }

  /// Reservation in [accountId] the goal can still use (allocation minus card holds).
  static int available(GoalsSnapshot s, String goalId, String accountId) => subtractExact(
    allocated(s, goalId)[accountId] ?? 0,
    held(s, goalId)[accountId] ?? 0,
  );

  /// Net spent in the goal's current cycle: purchases and withdrawals minus refunds.
  static int spent(GoalsSnapshot s, Goal goal) {
    var total = BigInt.zero;
    for (final l in s.links.where(
      (l) => l.goalId == goal.id && l.cycle == goal.cycle,
    )) {
      total += BigInt.from(l.spends ? l.amountMinor : -l.amountMinor);
    }
    if (total < BigInt.zero || total > BigInt.from(9223372036854775807)) {
      throw OverflowError();
    }
    return total.toInt();
  }

  /// Total already linked from entry [txId] to any goal, any role.
  static int linkedFrom(GoalsSnapshot s, String txId) => GoalEngine.sum(
    s.links.where((l) => l.txId == txId).map((l) => l.amountMinor),
  );

  /// The figures shown on a goal (D3 option A).
  static GoalProgress progress(GoalsSnapshot s, Goal goal) {
    final allocation = GoalEngine.sum(allocated(s, goal.id).values);
    final holds = GoalEngine.sum(held(s, goal.id).values);
    final reserved = subtractExact(allocation, holds);
    final used = spent(s, goal);
    final funded = goal.kind == Goal.emergency ? reserved : addExact(reserved, used);
    final gap = subtractExact(goal.targetMinor, funded);
    final short = <String>{};
    for (final accountId in allocated(s, goal.id).keys) {
      final inAccount = GoalEngine.sum(
        s.allocations.where((a) => a.accountId == accountId).map((a) => a.amountMinor),
      );
      if (GoalEngine.funding(s.balances[accountId] ?? 0, inAccount).shortfall > 0) {
        short.add(accountId);
      }
    }
    return GoalProgress(
      target: goal.targetMinor,
      reserved: reserved,
      spent: used,
      held: holds,
      funded: funded,
      toSetAside: gap < 0 ? 0 : gap,
      shortAccounts: short,
    );
  }

  /// Suggested monthly amount: towards the target date, or for an emergency fund towards the refill-by date.
  static Contribution contribution(
    GoalsSnapshot s,
    Goal goal,
    LocalDate today,
  ) {
    final p = progress(s, goal);
    final due = goal.kind == Goal.emergency ? (s.options[goal.id] ?? GoalOptions.none).refillBy : goal.dueDate;
    return GoalEngine.contribution(
      goal.targetMinor,
      p.funded < 0 ? 0 : p.funded,
      LocalDate.parse(goal.nextContributionDate),
      due == null ? null : LocalDate.parse(due),
      today,
    );
  }

  // ---- Linking ----

  /// The role an entry plays for [goal]: emergency funds record withdrawals, other goals purchases; an
  /// positive income or negative expense is a refund.
  static String roleFor(Goal goal, Tx tx) => isRefund(tx)
      ? GoalLink.refund
      : goal.kind == Goal.emergency
      ? GoalLink.withdrawal
      : GoalLink.purchase;

  static bool isRefund(Tx tx) =>
      tx.type == TxType.income && tx.amount > 0 || tx.type == TxType.expense && tx.amount < 0;

  /// Signed expense refunds use the same positive link amounts as income refunds.
  static int entryAmount(Tx tx) => tx.amount < 0 ? subtractExact(0, tx.amount) : tx.amount;

  /// D10: only real, saved entries in the goal's currency, dated today or earlier, and not fully linked.
  static String? linkableIssue(
    GoalsSnapshot s,
    Goal goal,
    Tx tx,
    LocalDate today,
  ) {
    if (goal.archived) return 'Reopen the goal before linking entries.';
    if (tx.type != TxType.expense && tx.type != TxType.income) {
      return 'Only expenses and refunds can be linked to a goal.';
    }
    if (tx.amount == 0 || tx.type == TxType.income && tx.amount < 0 || tx.amount == -9223372036854775808) {
      return 'Choose an expense or a refund with a supported amount.';
    }
    final account = s.accounts.where((a) => a.id == tx.accountId).firstOrNull;
    if (account == null || account.currency != goal.currency || (tx.currency != null && tx.currency != goal.currency)) {
      return 'Only entries in ${goal.currency} can be linked to this goal.';
    }
    if (LocalDate.fromEpochMs(tx.date).isAfter(today)) {
      return 'Link this entry once its date has passed.';
    }
    if (linkedFrom(s, tx.id) >= entryAmount(tx)) {
      return 'This entry is already fully linked.';
    }
    return null;
  }

  /// What is left of [tx] to link.
  static int linkable(GoalsSnapshot s, Tx tx) => subtractExact(entryAmount(tx), linkedFrom(s, tx.id));

  static bool _isCard(GoalsSnapshot s, String accountId) =>
      s.accounts.where((a) => a.id == accountId).firstOrNull?.isCard ?? false;

  /// The same source policy is used for discovery and for fresh new-link validation.
  static bool reservationEligible(
    GoalsSnapshot s,
    Goal goal,
    String accountId,
  ) => s.accounts.any(
    (a) => a.id == accountId && GoalEngine.eligible(a, s.groups, goal.currency),
  );

  /// D1/D2 option A defaults. Bank or cash purchase: release from the same account first, then from the
  /// largest other reservations. Card purchase: hold the amount in the largest reservation. Anything above
  /// what is reserved still counts as spent but releases nothing.
  static LinkPlan defaultPlan(GoalsSnapshot s, Goal goal, Tx tx, int amount) {
    final role = roleFor(goal, tx);
    if (role == GoalLink.refund) return LinkPlan(role: role, amount: amount);
    final free = {
      for (final e in allocated(s, goal.id).entries)
        if (reservationEligible(s, goal, e.key)) e.key: subtractExact(e.value, held(s, goal.id)[e.key] ?? 0),
    }..removeWhere((_, v) => v <= 0);
    final order = free.keys.toList()
      ..sort((a, b) {
        if (a == tx.accountId) return -1;
        if (b == tx.accountId) return 1;
        final c = free[b]!.compareTo(free[a]!);
        return c != 0 ? c : a.compareTo(b);
      });
    if (_isCard(s, tx.accountId)) {
      if (order.isEmpty) return LinkPlan(role: role, amount: amount);
      final account = order.first;
      return LinkPlan(
        role: role,
        amount: amount,
        holdAccountId: account,
        hold: _min(amount, free[account]!),
      );
    }
    final sources = <String, int>{};
    var left = amount;
    for (final account in order) {
      if (left == 0) break;
      final take = _min(left, free[account]!);
      sources[account] = take;
      left -= take;
    }
    return LinkPlan(role: role, amount: amount, sources: sources);
  }

  /// Checks a link against fresh state (inside the command's transaction). Throws [RuleViolation].
  static void validateLink(
    GoalsSnapshot s,
    Goal goal,
    Tx tx,
    LinkPlan plan,
    LocalDate today,
  ) {
    final issue = linkableIssue(s, goal, tx, today);
    if (issue != null) throw RuleViolation(issue);
    require(
      plan.role == roleFor(goal, tx),
      'This entry cannot be linked that way.',
    );
    require(plan.amount > 0, 'Enter a positive amount.');
    require(
      plan.amount <= linkable(s, tx),
      'The amount is more than what is left of this entry to link.',
    );
    require(
      plan.sources.values.every((v) => v > 0) && plan.hold >= 0 && plan.rereserve >= 0,
      'Amounts cannot be negative.',
    );
    if (plan.role == GoalLink.refund) {
      require(
        plan.sources.isEmpty && plan.hold == 0 && plan.holdAccountId == null,
        'A refund does not use reservations.',
      );
      require(
        plan.amount <= spent(s, goal),
        'The refund is more than what this goal has spent this cycle.',
      );
      require(
        plan.rereserve <= plan.amount,
        'You can reserve again at most the refunded amount.',
      );
      if (plan.rereserve > 0) {
        final account = s.accounts.where((a) => a.id == tx.accountId).firstOrNull;
        require(
          account != null && GoalEngine.eligible(account, s.groups, goal.currency),
          'The refund went to an account that cannot hold reservations. Reserve the money from the goal instead.',
        );
        final reservedThere = GoalEngine.sum(
          s.allocations.where((a) => a.accountId == tx.accountId).map((a) => a.amountMinor),
        );
        final balance = s.balances[tx.accountId] ?? 0;
        require(
          addExact(reservedThere, plan.rereserve) <= (balance < 0 ? 0 : balance),
          'There is not enough unreserved money in ${account!.name} to reserve the refund again.',
        );
      }
      return;
    }
    require(plan.rereserve == 0, 'Only refunds can be reserved again.');
    addExact(
      spent(s, goal),
      plan.amount,
    ); // Refuse an unrepresentable cycle total before writing.
    final card = _isCard(s, tx.accountId);
    require(
      !card || plan.sources.isEmpty,
      'A card purchase keeps its reservation until the card payment.',
    );
    require(
      card || plan.hold == 0,
      'Only card purchases wait for a card payment.',
    );
    require(
      (plan.hold > 0) == (plan.holdAccountId != null),
      'Choose the reservation to hold.',
    );
    require(
      addExact(GoalEngine.sum(plan.sources.values), plan.hold) <= plan.amount,
      'The reservations used are more than the linked amount.',
    );
    for (final e in plan.sources.entries) {
      require(
        reservationEligible(s, goal, e.key),
        'A chosen reservation account is no longer eligible. Review your choices.',
      );
      require(
        e.value <= available(s, goal.id, e.key),
        'Not that much is reserved for this goal in that account.',
      );
    }
    if (plan.hold > 0) {
      require(
        reservationEligible(s, goal, plan.holdAccountId!),
        'A chosen reservation account is no longer eligible. Review your choices.',
      );
      require(
        plan.hold <= available(s, goal.id, plan.holdAccountId!),
        'Not that much is reserved for this goal in that account.',
      );
    }
  }

  /// Card payment recorded: transfers from the hold's account to the card, dated on or after the
  /// purchase, adding up to at least the held amount. Worked out when reading (no hook in saving).
  static bool repaymentRecorded(GoalsSnapshot s, GoalLink link) {
    if (link.holdMinor <= 0 || link.holdAccountId == null) return false;
    final purchase = s.entries.where((t) => t.id == link.txId).firstOrNull;
    if (purchase == null) return false;
    var paid = 0;
    for (final t in s.entries) {
      if (t.type == TxType.transfer &&
          t.accountId == link.holdAccountId &&
          t.toAccountId == purchase.accountId &&
          t.date >= purchase.date &&
          t.amount > 0) {
        paid = addExact(paid, t.amount);
      }
    }
    return paid >= link.holdMinor;
  }

  // ---- Choosing entries ----

  /// Entries that can be linked to [goal] now, newest first (expenses, or income for refunds).
  static List<Tx> candidates(
    GoalsSnapshot s,
    Goal goal,
    LocalDate today, {
    bool refunds = false,
  }) =>
      s.entries
          .where(
            (t) =>
                (refunds ? isRefund(t) : t.type == TxType.expense && t.amount > 0) &&
                linkableIssue(s, goal, t, today) == null,
          )
          .toList()
        ..sort(
          (a, b) => b.date != a.date ? b.date.compareTo(a.date) : a.id.compareTo(b.id),
        );

  /// D6 "Possible purchases": unlinked expenses matching the goal's categories or tags within its date
  /// window (default: from the goal's creation to today). Never linked automatically.
  static List<Tx> suggestions(
    GoalsSnapshot s,
    Goal goal,
    LocalDate today, {
    int limit = 20,
  }) {
    final o = s.options[goal.id] ?? GoalOptions.none;
    if (!o.suggests || goal.archived) return const [];
    final from = o.from == null ? LocalDate.fromEpochMs(goal.createdAt) : LocalDate.parse(o.from!);
    final to = o.to == null ? today : minDate(LocalDate.parse(o.to!), today);
    final linkedHere = {
      for (final l in s.links.where((l) => l.goalId == goal.id)) l.txId,
    };
    return candidates(s, goal, today)
        .where((t) {
          final d = LocalDate.fromEpochMs(t.date);
          if (d.isBefore(from) || d.isAfter(to) || linkedHere.contains(t.id)) {
            return false;
          }
          final tags = t.tags.split(',').where((x) => x.isNotEmpty);
          return (t.categoryId != null && o.categoryIds.contains(t.categoryId)) || tags.any(o.tagIds.contains);
        })
        .take(limit)
        .toList();
  }

  static int _min(int a, int b) => a < b ? a : b;
}

/// What a link will do: [sources] releases reservations, [hold] keeps one as "waiting for card payment",
/// [rereserve] (refunds only) reserves the refund again in the refund's account.
class LinkPlan {
  const LinkPlan({
    required this.role,
    required this.amount,
    this.sources = const {},
    this.holdAccountId,
    this.hold = 0,
    this.rereserve = 0,
  });
  final String role;
  final int amount, hold, rereserve;
  final Map<String, int> sources;
  final String? holdAccountId;

  LinkPlan copyWith({
    int? amount,
    Map<String, int>? sources,
    Object? holdAccountId = _absent,
    int? hold,
    int? rereserve,
  }) => LinkPlan(
    role: role,
    amount: amount ?? this.amount,
    sources: sources ?? this.sources,
    holdAccountId: holdAccountId == _absent ? this.holdAccountId : holdAccountId as String?,
    hold: hold ?? this.hold,
    rereserve: rereserve ?? this.rereserve,
  );
}

const _absent = Object();

/// Figures for one goal. [reserved] excludes card holds (a held amount is already in [spent]);
/// [funded] = reserved + spent for trips and savings, reserved alone for an emergency fund (withdrawals
/// are a refill gap, not progress).
class GoalProgress {
  const GoalProgress({
    required this.target,
    required this.reserved,
    required this.spent,
    required this.held,
    required this.funded,
    required this.toSetAside,
    this.shortAccounts = const {},
  });
  final int target, reserved, spent, held, funded, toSetAside;
  final Set<String> shortAccounts;

  /// Funded share of the target, 0–1.
  double get fraction => target <= 0 ? 0 : (funded <= 0 ? 0 : (funded >= target ? 1 : funded / target));
}
