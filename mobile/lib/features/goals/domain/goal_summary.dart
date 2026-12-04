import 'dart:convert';

import 'package:orbit/core/utils/checked_math.dart';
import 'package:orbit/core/utils/dates.dart';
import 'package:orbit/core/utils/preconditions.dart';
import 'package:orbit/features/goals/domain/goal.dart';
import 'package:orbit/features/goals/domain/goal_engine.dart';
import 'package:orbit/features/goals/domain/goal_link_engine.dart';
import 'package:orbit/shared/ledger/domain/models.dart';

sealed class GoalsRead<T> {
  const GoalsRead();
}

class GoalsLoading<T> extends GoalsRead<T> {
  const GoalsLoading();
}

class GoalsUnavailable<T> extends GoalsRead<T> {
  const GoalsUnavailable(this.reason);
  final String reason;
}

class GoalsReady<T> extends GoalsRead<T> {
  const GoalsReady(this.value);
  final T value;
}

enum GoalAttentionReason { shortAccount, cardPaymentRecorded, renewalDue }

/// Current recorded figures. Reserved excludes holds; totalReserved includes them.
class GoalSummary {
  GoalSummary(
    this.goal,
    GoalProgress p,
    this.contribution,
    this.due,
    Iterable<GoalAttentionReason> reasons,
  ) : progress = GoalProgress(
        target: p.target,
        reserved: p.reserved,
        spent: p.spent,
        held: p.held,
        funded: p.funded,
        toSetAside: p.toSetAside,
        shortAccounts: Set.unmodifiable(p.shortAccounts),
      ),
      attention = Set.unmodifiable(reasons);
  final Goal goal;
  final GoalProgress progress;
  final Contribution contribution;
  final LocalDate? due;
  final Set<GoalAttentionReason> attention;
  int get totalReserved => addExact(progress.reserved, progress.held);
  int? get refillGap => goal.kind == Goal.emergency ? progress.toSetAside : null;
}

/// A SHARED account deficit, not an amount attributable to each of its goals.
class GoalAccountShortfall {
  GoalAccountShortfall(
    this.accountId,
    this.currency,
    this.minor,
    Iterable<String> goals,
  ) : goalIds = Set.unmodifiable(goals);
  final String accountId, currency;
  final int minor;
  final Set<String> goalIds;
}

class GoalCurrencyTotals {
  const GoalCurrencyTotals(
    this.reserved,
    this.spent,
    this.held,
    this.shortfall,
  );
  final int reserved, spent, held, shortfall;
}

class GoalsOverview {
  GoalsOverview(
    this.asOf,
    Iterable<GoalSummary> goals,
    Map<String, GoalCurrencyTotals> currencies,
    Iterable<GoalAccountShortfall> shortfalls,
  ) : goals = List.unmodifiable(goals),
      currencies = Map.unmodifiable(currencies),
      shortfalls = List.unmodifiable(shortfalls);
  final LocalDate asOf;
  final List<GoalSummary> goals;
  final Map<String, GoalCurrencyTotals> currencies;
  final List<GoalAccountShortfall> shortfalls;
}

/// Exact current-link provenance: entry date and link booking are separate facts.
class GoalPeriodLink {
  const GoalPeriodLink(
    this.linkId,
    this.goalId,
    this.cycle,
    this.txId,
    this.role,
    this.minor,
    this.entryDate,
    this.bookedAt,
  );
  final String linkId, goalId, txId, role;
  final int cycle, minor, bookedAt;
  final LocalDate entryDate;
  int get signedMinor => role == GoalLink.refund ? -minor : minor;
}

class GoalPeriodTotals {
  const GoalPeriodTotals({
    this.contributed = 0,
    this.used = 0,
    this.refunded = 0,
    this.released = 0,
    this.rereserved = 0,
  });
  final int contributed, used, refunded, released, rereserved;
  GoalPeriodTotals plus(GoalPeriodTotals b) => GoalPeriodTotals(
    contributed: addExact(contributed, b.contributed),
    used: addExact(used, b.used),
    refunded: addExact(refunded, b.refunded),
    released: addExact(released, b.released),
    rereserved: addExact(rereserved, b.rereserved),
  );
}

class GoalPeriodSummary {
  const GoalPeriodSummary(this.goal, this.totals, this.progressAtEnd);
  final Goal goal;
  final GoalPeriodTotals totals;
  final GoalsRead<GoalSummary> progressAtEnd;
}

class GoalPeriodOverview {
  GoalPeriodOverview(
    this.start,
    this.end,
    this.asOf,
    Iterable<GoalPeriodSummary> goals,
    Map<String, GoalPeriodTotals> currencies,
    Map<String, int> paidFromGoal,
    Iterable<GoalPeriodLink> links,
  ) : goals = List.unmodifiable(goals),
      currencies = Map.unmodifiable(currencies),
      paidFromGoal = Map.unmodifiable(paidFromGoal),
      links = List.unmodifiable(links);
  final LocalDate start, end, asOf;

  /// Totals describe CURRENT retained links, not a replay of links deleted later.
  final List<GoalPeriodSummary> goals;
  final Map<String, GoalPeriodTotals> currencies;
  final Map<String, int> paidFromGoal;
  final List<GoalPeriodLink> links;
  String get basis => 'Current retained links by entry date; reservation history by booking date';
}

abstract final class GoalSummaries {
  static const unavailable = 'Goal records need review before figures can be shown.';
  static GoalsRead<GoalsOverview> current(GoalsSnapshot s, LocalDate asOf) {
    if (s.error != null) return const GoalsUnavailable(unavailable);
    if (!s.loaded) return const GoalsLoading();
    try {
      _validate(s);
      final rows = <GoalSummary>[];
      final shorts = <GoalAccountShortfall>[];
      final totals = <String, GoalCurrencyTotals>{};
      for (final a in s.accounts) {
        final allocations = s.allocations.where((r) => r.accountId == a.id).toList();
        if (allocations.isEmpty) continue;
        require(s.balances.containsKey(a.id), 'Missing account balance.');
        final deficit = GoalEngine.funding(
          s.balances[a.id] ?? 0,
          GoalEngine.sum(allocations.map((r) => r.amountMinor)),
        ).shortfall;
        if (deficit > 0) {
          shorts.add(
            GoalAccountShortfall(
              a.id,
              a.currency,
              deficit,
              allocations.map((r) => r.goalId),
            ),
          );
        }
      }
      for (final g in s.goals) {
        final p = GoalLinkEngine.progress(s, g);
        final contribution = GoalLinkEngine.contribution(s, g, asOf);
        final date = g.kind == Goal.emergency ? s.options[g.id]?.refillBy : g.dueDate;
        final due = date == null ? null : LocalDate.parse(date);
        final reasons = <GoalAttentionReason>{
          if (p.shortAccounts.isNotEmpty) GoalAttentionReason.shortAccount,
          if (!g.archived && g.kind == Goal.sinking && due != null && !due.isAfter(asOf))
            GoalAttentionReason.renewalDue,
          if (s.links.any(
            (l) => l.goalId == g.id && GoalLinkEngine.repaymentRecorded(s, l),
          ))
            GoalAttentionReason.cardPaymentRecorded,
        };
        final row = GoalSummary(g, p, contribution, due, reasons);
        rows.add(row);
        final old = totals[g.currency] ?? const GoalCurrencyTotals(0, 0, 0, 0);
        totals[g.currency] = GoalCurrencyTotals(
          addExact(old.reserved, row.totalReserved),
          addExact(old.spent, p.spent),
          addExact(old.held, p.held),
          0,
        );
      }
      for (final d in shorts) {
        final old = totals[d.currency]!;
        totals[d.currency] = GoalCurrencyTotals(
          old.reserved,
          old.spent,
          old.held,
          addExact(old.shortfall, d.minor),
        );
      }
      return GoalsReady(GoalsOverview(asOf, rows, totals, shorts));
    } catch (_) {
      return const GoalsUnavailable(unavailable);
    }
  }

  static GoalsRead<GoalPeriodOverview> period(
    GoalsSnapshot s,
    LocalDate start,
    LocalDate end, {
    required LocalDate asOf,
  }) {
    final now = current(s, asOf);
    if (now is GoalsLoading<GoalsOverview>) return const GoalsLoading();
    if (now is! GoalsReady<GoalsOverview>) {
      return const GoalsUnavailable(unavailable);
    }
    if (start.isAfter(end) || end.isAfter(asOf)) {
      return const GoalsUnavailable(
        'Choose a completed date range within the snapshot day.',
      );
    }
    try {
      bool within(int ms) {
        final d = LocalDate.fromEpochMs(ms);
        return !d.isBefore(start) && !d.isAfter(end);
      }

      final entries = {for (final t in s.entries) t.id: t};
      final values = {for (final g in s.goals) g.id: const GoalPeriodTotals()};
      final paid = <String, int>{};
      final links = <GoalPeriodLink>[];
      final eventIds = <String>{};
      for (final e in s.events) {
        require(
          eventIds.add(e.id) && values.containsKey(e.goalId) && e.cycle > 0 && e.timestamp >= 0,
          'Invalid goal history.',
        );
        final g = now.value.goals.firstWhere((r) => r.goal.id == e.goalId).goal;
        final recorded = jsonDecode(e.snapshotJson);
        require(
          recorded is Map &&
              recorded['id'] == g.id &&
              recorded['currency'] == g.currency &&
              recorded['kind'] == g.kind &&
              recorded['cycle'] == e.cycle &&
              e.cycle <= g.cycle,
          'Invalid history provenance.',
        );
        require(
          const {
            'create',
            'edit',
            'archive',
            'reopen',
            'renew',
            'link',
            'use',
            'hold',
            'refund',
            'unlink',
            'carry',
            'complete',
            'reserve',
            'rereserve',
            'release',
            'holdRelease',
          }.contains(e.kind),
          'Invalid history kind.',
        );
        final moneyKind = const {
          'reserve',
          'rereserve',
          'release',
          'holdRelease',
          'use',
        }.contains(e.kind);
        require(
          moneyKind
              ? e.accountId != null &&
                    s.accounts.any((a) => a.id == e.accountId) &&
                    (const {'reserve', 'rereserve'}.contains(e.kind) ? e.deltaMinor > 0 : e.deltaMinor < 0)
              : e.deltaMinor == 0,
          'Invalid history delta.',
        );
        if (!within(e.timestamp)) continue;
        GoalPeriodTotals delta;
        switch (e.kind) {
          case 'reserve':
            require(e.deltaMinor > 0, 'Invalid contribution.');
            delta = GoalPeriodTotals(contributed: e.deltaMinor);
          case 'rereserve':
            require(e.deltaMinor > 0, 'Invalid re-reservation.');
            delta = GoalPeriodTotals(rereserved: e.deltaMinor);
          case 'release' || 'holdRelease':
            require(e.deltaMinor < 0, 'Invalid release.');
            delta = GoalPeriodTotals(released: subtractExact(0, e.deltaMinor));
          default:
            require(
              const {
                'create',
                'edit',
                'archive',
                'reopen',
                'renew',
                'link',
                'use',
                'hold',
                'refund',
                'unlink',
                'carry',
                'complete',
              }.contains(e.kind),
              'Invalid history kind.',
            );
            delta = const GoalPeriodTotals();
        }
        values[e.goalId] = values[e.goalId]!.plus(delta);
      }
      for (final l in s.links) {
        final tx = entries[l.txId]!; // Provenance required by _validate, never a guessed date.
        if (!within(tx.date)) continue;
        final row = GoalPeriodLink(
          l.id,
          l.goalId,
          l.cycle,
          l.txId,
          l.role,
          l.amountMinor,
          LocalDate.fromEpochMs(tx.date),
          l.createdAt,
        );
        links.add(row);
        values[l.goalId] = values[l.goalId]!.plus(
          l.spends ? GoalPeriodTotals(used: l.amountMinor) : GoalPeriodTotals(refunded: l.amountMinor),
        );
        paid[l.txId] = addExact(paid[l.txId] ?? 0, row.signedMinor);
      }
      final currencies = <String, GoalPeriodTotals>{};
      final rows = <GoalPeriodSummary>[];
      for (final row in now.value.goals) {
        final v = values[row.goal.id]!;
        currencies[row.goal.currency] = (currencies[row.goal.currency] ?? const GoalPeriodTotals()).plus(v);
        rows.add(
          GoalPeriodSummary(
            row.goal,
            v,
            end == asOf
                ? GoalsReady(row)
                : const GoalsUnavailable(
                    'Historical progress cannot be reconstructed from retained links and holds.',
                  ),
          ),
        );
      }
      return GoalsReady(
        GoalPeriodOverview(start, end, asOf, rows, currencies, paid, links),
      );
    } catch (_) {
      return const GoalsUnavailable(unavailable);
    }
  }

  static void _validate(GoalsSnapshot s) {
    final goals = {for (final g in s.goals) g.id: g};
    final accounts = {for (final a in s.accounts) a.id: a};
    final entries = {for (final t in s.entries) t.id: t};
    require(
      goals.length == s.goals.length && accounts.length == s.accounts.length && entries.length == s.entries.length,
      'Duplicate records.',
    );
    for (final g in s.goals) {
      GoalEngine.validate(g);
    }
    final allocationIds = <(String, String)>{};
    for (final a in s.allocations) {
      final g = goals[a.goalId];
      require(
        g != null &&
            !g.archived &&
            a.amountMinor > 0 &&
            accounts[a.accountId]?.currency == g.currency &&
            allocationIds.add((a.goalId, a.accountId)),
        'Invalid reservation.',
      );
    }
    final linkIds = <String>{}, entryAmounts = <String, int>{};
    for (final l in s.links) {
      final g = goals[l.goalId];
      final tx = entries[l.txId];
      require(
        g != null &&
            tx != null &&
            !tx.isOpeningBalance &&
            linkIds.add(l.id) &&
            l.amountMinor > 0 &&
            l.cycle > 0 &&
            l.cycle <= g.cycle &&
            l.createdAt >= 0 &&
            l.updatedAt >= l.createdAt &&
            GoalLink.roles.contains(l.role) &&
            (tx.type == TxType.expense && tx.amount != 0 || tx.type == TxType.income && tx.amount > 0) &&
            accounts[tx.accountId]?.currency == g.currency &&
            (tx.currency == null || tx.currency == g.currency) &&
            GoalLinkEngine.roleFor(g, tx) == l.role,
        'Invalid linked entry.',
      );
      entryAmounts[l.txId] = addExact(entryAmounts[l.txId] ?? 0, l.amountMinor);
      require(
        entryAmounts[l.txId]! <= GoalLinkEngine.entryAmount(tx!),
        'Linked amount exceeds entry.',
      );
      require(
        l.holdMinor >= 0 &&
            (l.holdMinor > 0) == (l.holdAccountId != null) &&
            l.rereservedMinor >= 0 &&
            l.rereservedMinor <= l.amountMinor &&
            l.sources.values.every((v) => v > 0) &&
            addExact(GoalEngine.sum(l.sources.values), l.holdMinor) <= l.amountMinor &&
            (l.spends ? l.rereservedMinor == 0 : l.sources.isEmpty && l.holdMinor == 0),
        'Invalid hold or source.',
      );
      for (final id in {
        ...l.sources.keys,
        if (l.holdAccountId != null) l.holdAccountId!,
      }) {
        require(
          accounts[id]?.currency == g!.currency,
          'Invalid reservation source.',
        );
      }
    }
    for (final g in s.goals) {
      for (final e in GoalLinkEngine.held(s, g.id).entries) {
        require(
          e.value <= (GoalLinkEngine.allocated(s, g.id)[e.key] ?? 0),
          'Hold exceeds reservation.',
        );
      }
    }
  }
}
