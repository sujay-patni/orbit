import 'package:orbit/core/utils/checked_math.dart';
import 'package:orbit/core/utils/collections.dart';
import 'package:orbit/core/utils/dates.dart';
import 'package:orbit/features/budgets/budgets.dart' show BudgetEntry;
import 'package:orbit/features/goals/goals.dart'
    show GoalPeriodTotals, GoalSummaries, GoalsLoading, GoalsReady, GoalsSnapshot, GoalsUnavailable;
import 'package:orbit/features/investments/investments.dart'
    show InvestmentPnlBookedEntry, InvestmentPnlReady, InvestmentPnlUnavailable;
import 'package:orbit/features/paper/paper.dart' show PaperPeriodItem, PaperState, PaperSummary;
import 'package:orbit/features/review/data/review_investment_model.dart';
import 'package:orbit/features/review/data/review_sources.dart';
import 'package:orbit/features/review/domain/merchant_key.dart';
import 'package:orbit/features/review/domain/monthly_review.dart';
import 'package:orbit/features/review/domain/review_explainer.dart';
import 'package:orbit/features/review/domain/review_note.dart';
import 'package:orbit/features/shared_money/shared_money.dart'
    show PersonalLoading, PersonalReady, PersonalUnavailable, SharedMonthLine, SharedMonthReady;
import 'package:orbit/shared/ledger/domain/ledger_view.dart';
import 'package:orbit/shared/ledger/domain/periods.dart';

sealed class ReviewResult {
  const ReviewResult();
}

class ReviewLoading extends ReviewResult {
  const ReviewLoading();
}

class ReviewBuilt extends ReviewResult {
  const ReviewBuilt(this.review);
  final MonthlyReview review;
}

/// Builds one month's review from loaded inputs. Pure Dart: no Flutter, no database, no clock.
abstract final class MonthlyReviewEngine {
  static const topPayees = 8;
  static const overflowMessage = 'A total exceeds the supported range.';
  static const loadingMessage = 'Loading…';

  /// D8: during the first 10 days of a labelled month the review opens on the month before.
  static const openPreviousUntilDay = 10;

  /// The month the review opens on for [today], following the month-start-day setting.
  static YearMonth defaultMonth(LocalDate today, LedgerView s) {
    final current = monthOf(today, s.settings);
    final start = monthPeriod(current, s.settings).start;
    return today.isBefore(start.plusDays(openPreviousUntilDay)) ? current.minusMonths(1) : current;
  }

  static ReviewResult build(YearMonth month, ReviewInputs input) {
    final s = input.ledger;
    if (!s.loaded ||
        input.personal is PersonalLoading ||
        input.legs is LegsLoading ||
        input.budgets is BudgetsLoading) {
      return const ReviewLoading();
    }
    final period = monthPeriod(month, s.settings);
    final goals = _goals(period, input.goals, input.asOf);
    final practice = _practice(period, input.paper);
    final shared = _shared(input.sharedMonth);
    final extra = [..._captureAttention(input.capturedWaiting), ..._sharedAttention(input.sharedMonth)];
    final personal = input.personal;
    final legs = input.legs;

    String? blocked;
    var attentionKind = AttentionKind.personalUnavailable;
    if (personal is PersonalUnavailable) {
      blocked = personal.message;
    } else if (legs is LegsUnavailable) {
      blocked = legs.reason;
      attentionKind = AttentionKind.investmentsUnavailable;
    }
    if (blocked != null) {
      final unavailable = blocked;
      return ReviewBuilt(
        MonthlyReview(
          month: month,
          period: period,
          currency: s.mainCurrency,
          summary: SectionUnavailable(unavailable),
          changes: SectionUnavailable(unavailable),
          categories: SectionUnavailable(unavailable),
          payees: SectionUnavailable(unavailable),
          budgets: SectionUnavailable(unavailable),
          goals: goals,
          practice: practice,
          shared: shared,
          investments: SectionUnavailable(unavailable),
          attention: [AttentionItem(attentionKind, unavailable), ...extra],
          capturedWaiting: input.capturedWaiting,
          late: SectionUnavailable(unavailable),
          sinceReviewed: _since(input.reviewed, null, s),
        ),
      );
    }
    final ready = personal as PersonalReady;
    final leftOut = (legs as LegsReady).byTxId;
    try {
      return ReviewBuilt(
        _build(
          month,
          period,
          s,
          ready,
          leftOut,
          goals,
          shared,
          input.budgets,
          input.reviewed,
          input.capturedWaiting,
          extra,
          practice,
          _pnl(period, input.investments),
        ),
      );
    } on OverflowError {
      return ReviewBuilt(
        MonthlyReview(
          month: month,
          period: period,
          currency: ready.currency,
          summary: const SectionUnavailable(overflowMessage),
          changes: const SectionUnavailable(overflowMessage),
          categories: const SectionUnavailable(overflowMessage),
          payees: const SectionUnavailable(overflowMessage),
          budgets: const SectionUnavailable(overflowMessage),
          goals: goals,
          practice: practice,
          shared: shared,
          investments: const SectionUnavailable(overflowMessage),
          attention: extra,
          capturedWaiting: input.capturedWaiting,
          late: const SectionUnavailable(overflowMessage),
          sinceReviewed: _since(input.reviewed, null, s),
        ),
      );
    }
  }

  static MonthlyReview _build(
    YearMonth month,
    Period period,
    LedgerView s,
    PersonalReady report,
    Map<String, LeftOutKind> leftOut,
    ReviewSection<List<GoalRow>> goals,
    ReviewSection<List<SharedMonthLine>> shared,
    ReviewBudgets budgets,
    ReviewNote? reviewed,
    ReviewSection<int> capturedWaiting,
    List<AttentionItem> extraAttention,
    ReviewSection<List<PaperPeriodItem>> practice,
    ReviewSection<InvestmentPnlReady> pnl,
  ) {
    final txById = {for (final t in s.txs) t.id: t};
    final kept = <ReviewLine>[];
    final out = <(ReviewLine, LeftOutKind)>[];
    for (final e in [...report.entries, ...report.excludedEntries]) {
      final tx = e.sourceTxId == null ? null : txById[e.sourceTxId];
      final line = ReviewLine(
        id: e.id,
        date: e.date,
        label: tx != null ? tx.note : e.label,
        categoryId: e.categoryId,
        income: e.flow.income,
        expense: e.flow.expense,
        txId: e.sourceTxId,
        itemId: e.itemId,
        createdAt: e.createdAt ?? tx?.createdAt,
      );
      final kind = e.sourceTxId == null ? null : leftOut[e.sourceTxId];
      if (kind != null) {
        out.add((line, kind));
      } else {
        kept.add(line);
      }
    }

    List<ReviewLine> inMonth(YearMonth m) {
      final p = monthPeriod(m, s.settings);
      return [
        for (final l in kept)
          if (p.containsEpoch(l.date) && (l.income != 0 || l.expense != 0)) l,
      ];
    }

    final now = inMonth(month);
    final previousMonth = month.minusMonths(1);
    final before = inMonth(previousMonth);
    final income = _sum(now, (l) => l.income), spending = _sum(now, (l) => l.expense);
    final leftOver = subtractExact(income, spending);

    int? spendingOf(YearMonth m) {
      final lines = inMonth(m);
      return lines.isEmpty ? null : _sum(lines, (l) => l.expense);
    }

    final earlier = [for (var i = 1; i <= 3; i++) spendingOf(month.minusMonths(i))].whereType<int>().toList();
    final outNow = [
      for (final o in out)
        if (period.containsEpoch(o.$1.date)) o,
    ];
    final outIncome = _sum(outNow.map((o) => o.$1), (l) => l.income);
    final outExpense = _sum(outNow.map((o) => o.$1), (l) => l.expense);

    final summary = ReviewSummary(
      income: ReviewAmount(income, [
        for (final l in now)
          if (l.income != 0) l,
      ]),
      spending: ReviewAmount(spending, [
        for (final l in now)
          if (l.expense != 0) l,
      ]),
      leftOver: leftOver,
      leftOverPercent: income > 0 ? _percentOf(leftOver, income) : null,
      previousSpending: _sum(before, (l) => l.expense),
      averageSpending: earlier.isEmpty ? null : _average(earlier),
      lastYearSpending: spendingOf(month.minusMonths(12)),
      netIncludingInvestments: outNow.isEmpty ? null : subtractExact(addExact(leftOver, outIncome), outExpense),
      previousLines: [
        for (final l in before)
          if (l.expense != 0) l,
      ],
      averageLines: [for (var i = 1; i <= 3; i++) ...inMonth(month.minusMonths(i)).where((l) => l.expense != 0)],
      lastYearLines: inMonth(month.minusMonths(12)).where((l) => l.expense != 0).toList(),
      netLines: [...now, for (final o in outNow) o.$1],
    );

    final categories = _categories(s, now, before);
    final previousByCategory = <String, List<ReviewLine>>{};
    for (final l in before) {
      if (l.expense != 0) previousByCategory.putIfAbsent(_categoryKey(s, l), () => []).add(l);
    }

    return MonthlyReview(
      month: month,
      period: period,
      currency: report.currency,
      summary: SectionReady(summary),
      changes: SectionReady(ReviewExplainer.explain(categories, previousByCategory)),
      categories: SectionReady(categories),
      payees: SectionReady(_payees(now, before)),
      budgets: _budgets(budgets, period, s, kept),
      goals: goals,
      practice: practice,
      shared: shared,
      investments: SectionReady(_investments(outNow, pnl)),
      attention: [
        ..._attention(s, now),
        // F8 (or the read) could not give the month's profit/loss: never "No issues found" beside it.
        if (pnl case SectionUnavailable(:final reason) when reason != ReviewInvestmentModel.loading)
          AttentionItem(AttentionKind.investmentsUnavailable, reason),
        ...extraAttention,
      ],
      capturedWaiting: capturedWaiting,
      late: SectionReady(_late(period, now)),
      sinceReviewed: _since(reviewed, fingerprintOf(s, now, categories), s),
    );
  }

  /// Totals remembered by "Mark as reviewed"; null when the month cannot be built.
  static ReviewFingerprint? fingerprint(MonthlyReview r, LedgerView s) {
    final summary = r.summary, categories = r.categories;
    if (summary is! SectionReady<ReviewSummary> || categories is! SectionReady<List<CategoryRow>>) return null;
    final lines = {...summary.value.income.lines, ...summary.value.spending.lines};
    return fingerprintOf(s, lines.toList(), categories.value);
  }

  static ReviewFingerprint fingerprintOf(LedgerView s, List<ReviewLine> now, List<CategoryRow> categories) =>
      ReviewFingerprint(
        monthStartDay: s.settings.monthStartDay,
        monthStartWeekend: s.settings.monthStartWeekend,
        income: _sum(now, (l) => l.income),
        spending: _sum(now, (l) => l.expense),
        entryCount: now.length,
        categories: {
          for (final c in categories)
            if (c.current != 0) c.key: c.current,
        },
      );

  static SinceReviewed _since(ReviewNote? note, ReviewFingerprint? current, LedgerView s) {
    final at = note?.reviewedAt, was = note?.fingerprint;
    if (at == null || was == null) return const NotReviewed();
    if (was.monthStartDay != s.settings.monthStartDay || was.monthStartWeekend != s.settings.monthStartWeekend) {
      return BoundariesChanged(at);
    }
    if (current == null) return UnchangedSinceReview(at);
    final changes = <FingerprintChange>[
      if (was.income != current.income) FingerprintChange(FingerprintField.income, was.income, current.income),
      if (was.spending != current.spending)
        FingerprintChange(FingerprintField.spending, was.spending, current.spending),
      for (final key in ({...was.categories.keys, ...current.categories.keys}.toList()..sort()))
        if ((was.categories[key] ?? 0) != (current.categories[key] ?? 0))
          FingerprintChange(
            FingerprintField.category,
            was.categories[key] ?? 0,
            current.categories[key] ?? 0,
            label: key.isEmpty ? LedgerView.modifiedBal : (s.categoryById[key]?.name ?? 'Deleted category'),
          ),
      if (was.entryCount != current.entryCount)
        FingerprintChange(FingerprintField.entryCount, was.entryCount, current.entryCount),
    ];
    return changes.isEmpty ? UnchangedSinceReview(at) : ChangedSinceReview(at, changes);
  }

  static String _categoryKey(LedgerView s, ReviewLine l) => s.topCategory(l.categoryId)?.id ?? '';

  static List<CategoryRow> _categories(LedgerView s, List<ReviewLine> now, List<ReviewLine> before) {
    final current = <String, List<ReviewLine>>{};
    for (final l in now) {
      if (l.expense != 0) current.putIfAbsent(_categoryKey(s, l), () => []).add(l);
    }
    final previous = <String, int>{};
    for (final l in before) {
      if (l.expense != 0) {
        final key = _categoryKey(s, l);
        previous[key] = addExact(previous[key] ?? 0, l.expense);
      }
    }
    final rows = [
      for (final key in {...current.keys, ...previous.keys})
        CategoryRow(
          key: key,
          label: key.isEmpty ? LedgerView.modifiedBal : s.categoryById[key]!.name,
          current: _sum(current[key] ?? const [], (l) => l.expense),
          previous: previous[key] ?? 0,
          lines: current[key] ?? const [],
          previousLines: [
            for (final l in before)
              if (l.expense != 0 && _categoryKey(s, l) == key) l,
          ],
        ),
    ];
    return sortedByStable(rows, (r) => r.current, descending: true);
  }

  static List<PayeeRow> _payees(List<ReviewLine> now, List<ReviewLine> before) {
    final current = <String, List<ReviewLine>>{};
    for (final l in now) {
      if (l.expense != 0) current.putIfAbsent(MerchantKey.of(l.label), () => []).add(l);
    }
    final previous = <String, int>{};
    for (final l in before) {
      if (l.expense != 0) {
        final key = MerchantKey.of(l.label);
        previous[key] = addExact(previous[key] ?? 0, l.expense);
      }
    }
    final rows = [
      for (final e in current.entries)
        PayeeRow(
          key: e.key,
          label: MerchantKey.display(e.value.first.label),
          current: _sum(e.value, (l) => l.expense),
          previous: previous[e.key] ?? 0,
          lines: e.value,
          previousLines: [
            for (final l in before)
              if (l.expense != 0 && MerchantKey.of(l.label) == e.key) l,
          ],
        ),
    ];
    return sortedByStable(rows, (r) => r.current, descending: true).take(topPayees).toList();
  }

  /// F3's summaries for every budget period overlapping the month (PLAN 5.7). F4 keeps no formula: limit,
  /// carry and used are F3's, on each budget's own basis. A budget whose period differs from the month (weekly,
  /// or another month start day) gives one row per overlapping period, labelled with its dates.
  static ReviewSection<List<BudgetRow>> _budgets(
    ReviewBudgets budgets,
    Period month,
    LedgerView s,
    List<ReviewLine> lines,
  ) {
    switch (budgets) {
      case BudgetsLoading():
        return const SectionUnavailable('Loading budgets…');
      case BudgetsUnavailable(:final reason):
        return SectionUnavailable(reason);
      case BudgetsReady(:final engine):
        final summaries = engine.summariesOverlapping(month, month.start);
        if (summaries.any((b) => b.used == null)) {
          return const SectionUnavailable('Budget spending is unavailable for this month.');
        }
        final byId = {for (final l in lines) l.id: l};
        final txById = {for (final t in s.txs) t.id: t};
        final perBudget = <String, int>{};
        for (final b in summaries) {
          perBudget[b.budgetId] = (perBudget[b.budgetId] ?? 0) + 1;
        }
        final rows = <BudgetRow>[];
        for (final b in summaries) {
          final budget = engine.budget(b.budgetId);
          final entries = budget == null ? const <BudgetEntry>[] : engine.entries(budget, b.period) ?? const [];
          final split = perBudget[b.budgetId]! > 1 || b.period != month;
          rows.add(
            BudgetRow(
              id: '${b.budgetId}/${b.periodKey}',
              label: split ? '${b.label} (${b.period.start} to ${b.period.endInclusive})' : b.label,
              limit: b.limit,
              used: b.used!,
              lines: [
                for (final e in entries)
                  byId[e.id] ??
                      ReviewLine(
                        id: e.id,
                        date: e.date.startOfDayEpochMs,
                        label: txById[e.sourceTxId]?.note ?? '',
                        categoryId: e.categoryId,
                        income: 0,
                        expense: e.amount,
                        txId: e.sourceTxId,
                      ),
              ],
            ),
          );
        }
        return SectionReady(rows);
    }
  }

  /// F8's period summary as F8 gives it; F4 adds nothing to it (PLAN section 3, rulings 19 and 31).
  static ReviewSection<InvestmentPnlReady> _pnl(Period period, ReviewInvestmentSource? source) => switch (source) {
    null => const SectionHidden(),
    ReviewInvestmentLoading() => const SectionUnavailable(ReviewInvestmentModel.loading),
    ReviewInvestmentUnreadable(:final reason) => SectionUnavailable(reason),
    final ReviewInvestmentReady ready => switch (ready.summaryFor(period.start, period.endInclusive)) {
      final InvestmentPnlReady pnl => SectionReady(pnl),
      InvestmentPnlUnavailable(:final reason) => SectionUnavailable(reason),
    },
  };

  static InvestmentsSummary _investments(
    List<(ReviewLine, LeftOutKind)> outNow,
    ReviewSection<InvestmentPnlReady> pnl,
  ) {
    final byKind = <LeftOutKind, List<ReviewLine>>{};
    for (final (line, kind) in outNow) {
      byKind.putIfAbsent(kind, () => []).add(line);
    }
    ReviewAmount amount(LeftOutKind kind, int Function(ReviewLine) pick) {
      final lines = byKind[kind] ?? const <ReviewLine>[];
      return ReviewAmount(_sum(lines, pick), lines);
    }

    // The left-out list stays whole (ruling 19). The screen takes profit/loss and charges only from F8's summary
    // and shows per-kind totals only for write-offs and trading, which that summary does not cover.
    // Gains and trading are signed results, the rest expense entries; a reversed entry nets inside its kind.
    int net(ReviewLine l) => subtractExact(l.income, l.expense);
    int cost(ReviewLine l) => subtractExact(l.expense, l.income);
    // Drill-down lines are picked by F8's own entry ids, never by F4's kinds.
    final ready = pnl is SectionReady<InvestmentPnlReady> ? pnl.value : null;
    final pnlIds = {...?ready?.sales.expand((s) => s.pnlEntryIds)};
    final chargeIds = {...?ready?.bookedCharges.map((c) => c.txId)};
    // F8's separate figures when its summary is ready (F8 signs them negative for a cost); else the left-out kind.
    ReviewAmount? adjustment(LeftOutKind kind, int? f8Signed, List<InvestmentPnlBookedEntry>? f8Entries) {
      if (f8Signed == null || f8Entries == null) {
        return byKind.containsKey(kind) ? amount(kind, cost) : null;
      }
      final ids = {for (final e in f8Entries) e.txId};
      if (ids.isEmpty && f8Signed == 0) return null;
      return ReviewAmount(subtractExact(0, f8Signed), [
        for (final (line, _) in outNow)
          if (ids.contains(line.txId)) line,
      ]);
    }

    return InvestmentsSummary(
      byKind: {
        for (final kind in byKind.keys)
          kind: amount(kind, kind == LeftOutKind.gain || kind == LeftOutKind.trading ? net : cost),
      },
      pnl: pnl,
      pnlLines: [
        for (final (line, _) in outNow)
          if (pnlIds.contains(line.txId)) line,
      ],
      chargeLines: [
        for (final (line, _) in outNow)
          if (chargeIds.contains(line.txId)) line,
      ],
      writeOffs: adjustment(LeftOutKind.writeOff, ready?.writeOffPaise, ready?.writeOffEntries),
      ipoAdjustments: adjustment(LeftOutKind.ipoAdjustment, ready?.ipoDifferencePaise, ready?.ipoAdjustmentEntries),
    );
  }

  static List<AttentionItem> _captureAttention(ReviewSection<int> state) => [
    if (state case SectionReady<int>(:final value) when value > 0)
      AttentionItem(
        AttentionKind.capturedWaiting,
        '$value captured ${value == 1 ? 'payment' : 'payments'} to review',
        count: value,
      ),
  ];

  static List<AttentionItem> _attention(LedgerView s, List<ReviewLine> now) {
    final uncategorised = [
      for (final l in now)
        if (l.categoryId == null && l.expense != 0) l,
    ];
    return [
      if (uncategorised.isNotEmpty)
        AttentionItem(
          AttentionKind.noCategory,
          '${uncategorised.length} ${uncategorised.length == 1 ? 'entry' : 'entries'} without a category',
          count: uncategorised.length,
          amount: _sum(uncategorised, (l) => l.expense),
          lines: uncategorised,
        ),
    ];
  }

  static LateEntries _late(Period period, List<ReviewLine> now) {
    final late = [
      for (final l in now)
        if (l.createdAt != null && l.createdAt! >= period.endEpoch) l,
    ];
    return LateEntries(late, _sum(late, (l) => l.income), _sum(late, (l) => l.expense));
  }

  /// Fallback until F6's per-month summary: reserve / release events dated in the month, and the amount held
  /// in the goal's current cycle at month end (or now, for the current month).
  /// F6's period summary only (PLAN 5.7): no goal formula or history replay of F4's own. The current month is
  /// covered up to [asOf]; F6's "unavailable" (bad records, future month, past progress) is shown as given.
  static ReviewSection<List<GoalRow>> _goals(Period period, GoalsSnapshot? g, LocalDate asOf) {
    if (g == null) return const SectionUnavailable(loadingMessage);
    final through = period.endInclusive.isAfter(asOf) ? asOf : period.endInclusive;
    switch (GoalSummaries.period(g, period.start, through, asOf: asOf)) {
      case GoalsLoading():
        return const SectionUnavailable(loadingMessage);
      case GoalsUnavailable(:final reason):
        return SectionUnavailable(reason);
      case GoalsReady(:final value):
        return SectionReady([
          for (final row in value.goals)
            if (!row.goal.archived || _moved(row.totals))
              GoalRow(
                goalId: row.goal.id,
                name: row.goal.name,
                currency: row.goal.currency,
                target: row.goal.targetMinor,
                through: through,
                setAside: row.totals.contributed,
                used: row.totals.used,
                refunded: row.totals.refunded,
                released: row.totals.released,
                rereserved: row.totals.rereserved,
                reservedNow: switch (row.progressAtEnd) {
                  GoalsReady(:final value) => value.totalReserved,
                  _ => null,
                },
                progressNote: switch (row.progressAtEnd) {
                  GoalsUnavailable(:final reason) => reason,
                  GoalsLoading() => loadingMessage,
                  GoalsReady() => null,
                },
              ),
        ]);
    }
  }

  /// F2's practice summary only: damaged portfolios, missing prices and hidden archived portfolios are F2's.
  static ReviewSection<List<PaperPeriodItem>> _practice(Period period, PaperState? paper) {
    if (paper == null) return const SectionHidden();
    if (paper.error != null) return SectionUnavailable(paper.error!);
    final snapshot = paper.snapshot;
    if (!paper.loaded || snapshot == null) return const SectionUnavailable(loadingMessage);
    final items = PaperSummary.forPeriod(snapshot, period.start, period.endInclusive);
    return items.isEmpty ? const SectionHidden() : SectionReady(items);
  }

  static bool _moved(GoalPeriodTotals t) =>
      t.contributed != 0 || t.used != 0 || t.refunded != 0 || t.released != 0 || t.rereserved != 0;

  /// F5's lines as F5 gives them; F4 only drops all-zero lines.
  static ReviewSection<List<SharedMonthLine>> _shared(ReviewSection<SharedMonthReady> month) => switch (month) {
    SectionHidden() => const SectionHidden(),
    SectionUnavailable(:final reason) => SectionUnavailable(reason),
    SectionReady(:final value) => SectionReady([
      for (final line in value.lines)
        if (!line.isEmpty) line,
    ]),
  };

  static List<AttentionItem> _sharedAttention(ReviewSection<SharedMonthReady> month) => [
    if (month case SectionReady(value: SharedMonthReady(:final needsReview)) when needsReview > 0)
      AttentionItem(
        AttentionKind.sharedReview,
        '$needsReview shared ${needsReview == 1 ? 'change' : 'changes'} to review in People',
        count: needsReview,
      ),
  ];

  static int _sum(Iterable<ReviewLine> lines, int Function(ReviewLine) pick) =>
      lines.fold(0, (a, l) => addExact(a, pick(l)));

  static int _percentOf(int part, int whole) {
    final scaled = BigInt.from(part) * BigInt.from(200) ~/ BigInt.from(whole);
    return (scaled.isNegative ? (scaled - BigInt.one) ~/ BigInt.two : (scaled + BigInt.one) ~/ BigInt.two).toInt();
  }

  static int _average(List<int> values) {
    final total = values.fold(BigInt.zero, (a, v) => a + BigInt.from(v));
    return (total ~/ BigInt.from(values.length)).toInt();
  }
}

/// Month names for sentences ("vs September").
String monthName(YearMonth m) => const [
  'January',
  'February',
  'March',
  'April',
  'May',
  'June',
  'July',
  'August',
  'September',
  'October',
  'November',
  'December',
][m.month - 1];
