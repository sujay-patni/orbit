import 'package:orbit/core/preferences/settings.dart';
import 'package:orbit/core/utils/checked_math.dart' show subtractExact, OverflowError;
import 'package:orbit/core/utils/dates.dart';
import 'package:orbit/features/budgets/domain/budget_plan.dart';
import 'package:orbit/features/shared_money/shared_money.dart' show PersonalReady, PersonalReport, PersonalReportEntry;
import 'package:orbit/shared/ledger/domain/budgets.dart';
import 'package:orbit/shared/ledger/domain/ledger_view.dart';
import 'package:orbit/shared/ledger/domain/models.dart';
import 'package:orbit/shared/ledger/domain/periods.dart';

/// Everything the engine reads. Pure data; no Flutter, no database.
class BudgetInputs {
  const BudgetInputs({
    required this.view,
    required this.personal,
    this.plans = const {},
    this.excludedTxIds = const {},
    this.marks = const {},
  });

  /// Budgets, entries, categories, settings (and the card display setting for the Ledger basis).
  final LedgerView view;

  /// F5's report; anything but [PersonalReady] makes personal-share budgets "unavailable", never zero.
  final PersonalReport personal;

  /// Settings by budget id; a budget without one is legacy (PLAN 5.1).
  final Map<String, BudgetPlan> plans;

  /// Ledger entries left out of spending on both bases (decision F, rulings 18 and 19.1): F8's
  /// `InvestmentLegs.outOfIncomeAndSpending` and F2's `TradingRecords.ownedTxIds`. Empty until they land.
  final Set<String> excludedTxIds;

  /// Fired alerts.
  final Set<BudgetMark> marks;
}

enum BudgetStatus { ok, near, over, unavailable }

/// One budget in one period: the read shape for screens, Home (F7) and Monthly review (F4) (PLAN 5.4).
/// Amounts are main-currency minor units.
class BudgetSummary {
  const BudgetSummary({
    required this.budgetId,
    required this.label,
    required this.categoryId,
    required this.kind,
    required this.basis,
    required this.period,
    required this.periodKey,
    required this.limit,
    required this.carried,
    required this.used,
    required this.status,
    required this.daysLeft,
    required this.alertsOn,
    required this.firedThresholds,
  });

  /// The budget's id, or [LedgerView.impliedTotal] for "total of category budgets".
  final String budgetId, label;

  /// Null = the overall budget.
  final String? categoryId;
  final BudgetPeriodKind kind;
  final BudgetBasis basis;
  final Period period;

  /// `YYYYMM` (monthly) or `YYYYMMDD` (weekly start), as in the `budget/{id}/{period}` route.
  final String periodKey;

  /// Existing monthly route label from the evaluated period, never from the device's calendar month.
  /// Weekly routes carry the exact evaluated week start, never a YearMonth conversion.
  String get detailRoute => kind == BudgetPeriodKind.weekly
      ? 'budget/${Uri.encodeComponent(budgetId)}/$periodKey'
      : 'budget/${Uri.encodeComponent(budgetId)}/${YearMonth(int.parse(periodKey.substring(0, 4)), int.parse(periodKey.substring(4)))}';

  /// The period's limit including [carried] (negative carry = overspend carried in).
  final int limit, carried;

  /// Null when the spending basis is unavailable.
  final int? used;
  final BudgetStatus status;

  /// Days from the given day to the end of the period, that day included; 0 for past periods.
  final int daysLeft;
  final bool alertsOn;
  final List<int> firedThresholds;

  bool get isOverall => categoryId == null;
  bool get isImpliedTotal => budgetId == LedgerView.impliedTotal;
  static int? _difference(int a, int b) {
    try {
      return subtractExact(a, b);
    } on OverflowError {
      return null;
    }
  }

  int? get signedRemaining => used == null ? null : _difference(limit, used!);
  int? get remaining {
    final left = signedRemaining;
    return left == null ? null : (left > 0 ? left : 0);
  }

  int? get over => used == null ? null : (used! > limit ? _difference(used!, limit) : 0);

  /// "About ₹X/day left"; null for unavailable amounts, no remaining amount or past periods.
  int? get perDayLeft => remaining == null || remaining == 0 || daysLeft <= 0 ? null : remaining! ~/ daysLeft;

  /// Used as a percent of the limit, rounded down; null if unavailable or the limit is not positive.
  int? get percent {
    if (used == null || limit <= 0) return null;
    final p = BigInt.from(used!) * BigInt.from(100) ~/ BigInt.from(limit);
    return p < BigInt.from(-9223372036854775808) || p > BigInt.from(9223372036854775807) ? null : p.toInt();
  }
}

/// One counted spending row (a ledger entry or a personal-report row), for totals and drill-down.
class BudgetEntry {
  const BudgetEntry(
    this.id,
    this.date,
    this.categoryId,
    this.amount,
    this.sourceTxId, {
    this.personal,
  });
  final String id;
  final LocalDate date;
  final String? categoryId, sourceTxId;
  final int amount;

  /// Original canonical reporting identity/label/owner; never a fabricated ledger transaction.
  final PersonalReportEntry? personal;
}

/// One monthly drill-down, using exactly the summary and counted rows the engine evaluates.
class BudgetDetail {
  BudgetDetail(this.summary, List<BudgetEntry>? entries)
    : entries = entries == null ? null : List.unmodifiable(entries);
  final BudgetSummary summary;
  final List<BudgetEntry>? entries;
}

/// Guided-setup suggestion for one category (or the overall when [categoryId] is null) (PLAN 2.9).
class BudgetSuggestion {
  const BudgetSuggestion(
    this.categoryId,
    this.months,
    this.perMonth,
    this.average,
    this.lowest,
    this.highest,
    this.suggested,
  );
  final String? categoryId;
  final List<YearMonth> months;
  final List<int> perMonth;
  final int average, lowest, highest, suggested;
}

/// Budgets for 0.5 (PLAN section 2). Build one per input snapshot; results are cached per budget.
/// Reading never writes marks: [newMarks] only says which ones to write.
class BudgetEngine {
  BudgetEngine(this.inputs);
  final BudgetInputs inputs;

  LedgerView get _view => inputs.view;
  late final List<Budget> _budgets = _view.budgets;
  late final Budget? _overall = _budgets.where((b) => b.categoryId == null).firstOrNull;
  late final List<Budget> _categoryBudgets = _budgets.where((b) => b.categoryId != null).toList();
  late final Set<String> _budgetedCategories = {for (final b in _categoryBudgets) b.categoryId!};

  BudgetPlan planOf(Budget b) => inputs.plans[b.id] ?? BudgetPlan.legacy(b.id);
  Budget? budget(String id) => _budgets.where((b) => b.id == id).firstOrNull;

  // ---- Periods (PLAN 2.2) ----

  Settings _monthSettings(BudgetPlan p) => p.monthStartDay == null
      ? _view.settings
      : _view.settings.copyWith(monthStartDay: p.monthStartDay, monthStartWeekend: Settings.weekendNone);

  /// The period of [b] that contains [d].
  Period periodOf(Budget b, LocalDate d) {
    final plan = planOf(b);
    if (plan.kind == BudgetPeriodKind.weekly) {
      final start = d.previousOrSame(plan.weekStartDay);
      return Period(start, start.plusWeeks(1));
    }
    final s = _monthSettings(plan);
    return monthPeriod(monthOf(d, s), s);
  }

  Period nextPeriod(Budget b, Period p) => periodOf(b, p.endExclusive);
  Period previousPeriod(Budget b, Period p) => periodOf(b, p.start.minusDays(1));

  /// The label month follows the rules in `monthPeriod`.
  YearMonth _label(Budget b, Period p) => monthOf(p.start, _monthSettings(planOf(b)));

  String periodKey(Budget b, Period p) => planOf(b).kind == BudgetPeriodKind.weekly
      ? '${p.start.year.toString().padLeft(4, '0')}${_two(p.start.month)}${_two(p.start.day)}'
      : '${_label(b, p).key}';

  /// The period for a route key (rulings 21): `YYYYMM` for monthly budgets, `YYYYMMDD` (a week start) for
  /// weekly ones. Null for anything else, so a bad key leaves the route.
  Period? periodForKey(Budget b, String key) {
    final plan = planOf(b);
    if (!RegExp(r'^\d+$').hasMatch(key)) return null;
    try {
      if (plan.kind == BudgetPeriodKind.monthly && key.length == 6) {
        final ym = YearMonth(int.parse(key.substring(0, 4)), int.parse(key.substring(4)));
        final s = _monthSettings(plan);
        return monthPeriod(ym, s);
      }
      if (plan.kind == BudgetPeriodKind.weekly && key.length == 8) {
        final y = int.parse(key.substring(0, 4)), m = int.parse(key.substring(4, 6)), d = int.parse(key.substring(6));
        if (m < 1 || m > 12 || d < 1 || d > lengthOfMonth(y, m)) return null;
        final start = LocalDate(y, m, d);
        if (start.dayOfWeek != plan.weekStartDay) return null;
        return Period(start, start.plusWeeks(1));
      }
    } on ArgumentError {
      return null;
    }
    return null;
  }

  // ---- Limits (PLAN 2.4, 2.5) ----

  /// The period's amount before rollover: monthly from the core `budgets` rows, weekly from the plan.
  int baseLimit(Budget b, Period p) {
    final plan = planOf(b);
    return plan.kind == BudgetPeriodKind.weekly ? plan.weekAmountFor(p.start, b.amount) : b.amountFor(_label(b, p));
  }

  /// Carry into [p], chained from the rollover start (D1); 0 without rollover; null if spending is unavailable.
  int? carried(Budget b, Period p) {
    final plan = planOf(b);
    final from = plan.rolloverFrom;
    if (!plan.rollover || from == null) return 0;
    var q = periodOf(b, from);
    var carry = 0;
    while (q.start.isBefore(p.start)) {
      final u = used(b, q);
      if (u == null) return null;
      final left = baseLimit(b, q) + carry - u;
      carry = left > 0 && plan.carryUnused
          ? left
          : left < 0 && plan.carryOverspend
          ? left
          : 0;
      q = nextPeriod(b, q);
    }
    return carry;
  }

  // ---- Spending (PLAN 2.1, 2.3) ----

  bool _inCategory(String? entryCategory, String? budgetCategory) =>
      budgetCategory == null ||
      entryCategory == budgetCategory ||
      _view.topCategory(entryCategory)?.id == budgetCategory;

  late final List<BudgetEntry> _ledgerExpenses = [
    for (final t in _view.txs)
      if (!inputs.excludedTxIds.contains(t.id))
        if (_view.flowOf(t).expense case final e when e != 0)
          BudgetEntry(t.id, LocalDate.fromEpochMs(t.date), t.categoryId, e, t.id),
  ];

  late final List<BudgetEntry>? _personalExpenses = switch (inputs.personal) {
    PersonalReady(:final entries) => [
      for (final e in entries)
        if (e.flow.expense != 0 && (e.sourceTxId == null || !inputs.excludedTxIds.contains(e.sourceTxId)))
          BudgetEntry(e.id, LocalDate.fromEpochMs(e.date), e.categoryId, e.flow.expense, e.sourceTxId, personal: e),
    ],
    _ => null,
  };

  List<BudgetEntry>? _expenses(BudgetBasis basis) => basis == BudgetBasis.ledger ? _ledgerExpenses : _personalExpenses;

  final Map<String, List<BudgetEntry>?> _counted = {};

  /// Every entry [b] counts, all dates, newest first; null when its basis is unavailable.
  List<BudgetEntry>? _countedFor(Budget b) => _counted.putIfAbsent(
    b.id,
    () => _expenses(planOf(b).basis)?.where((e) => _inCategory(e.categoryId, b.categoryId)).toList(),
  );

  /// Entries [b] counts in [p] (drill-down, PLAN 2.6); null when unavailable.
  List<BudgetEntry>? entries(Budget b, Period p) => _countedFor(b)?.where((e) => p.contains(e.date)).toList();

  int? used(Budget b, Period p) => entries(b, p)?.fold<int>(0, (s, e) => s + e.amount);

  /// Spending in categories without a category budget (PLAN 2.1), on [basis] in [p]; null when unavailable.
  List<BudgetEntry>? otherEntries(BudgetBasis basis, Period p) => _expenses(basis)
      ?.where(
        (e) =>
            p.contains(e.date) &&
            !_budgetedCategories.contains(e.categoryId) &&
            !_budgetedCategories.contains(_view.topCategory(e.categoryId)?.id),
      )
      .toList();

  int? otherSpending(BudgetBasis basis, Period p) => otherEntries(basis, p)?.fold<int>(0, (s, e) => s + e.amount);

  // ---- Summaries (PLAN 5.4) ----

  BudgetSummary summaryFor(Budget b, Period p, LocalDate today) {
    final plan = planOf(b);
    final u = used(b, p);
    final carry = u == null ? 0 : (carried(b, p) ?? 0);
    final limit = baseLimit(b, p) + carry;
    return BudgetSummary(
      budgetId: b.id,
      label: b.categoryId == null ? LedgerView.totalBudget : _view.categoryLabel(b.categoryId),
      categoryId: b.categoryId,
      kind: plan.kind,
      basis: plan.basis,
      period: p,
      periodKey: periodKey(b, p),
      limit: limit,
      carried: carry,
      used: u,
      status: _status(plan, limit, u),
      daysLeft: _daysLeft(p, today),
      alertsOn: plan.alertsOn,
      firedThresholds: [
        for (final m in inputs.marks)
          if (m.budgetId == b.id && m.periodStart == p.start) m.percent,
      ]..sort(),
    );
  }

  BudgetStatus _status(BudgetPlan plan, int limit, int? used) {
    if (used == null) return BudgetStatus.unavailable;
    if (used > limit) return BudgetStatus.over;
    final near = plan.alertsOn && plan.thresholds.isNotEmpty
        ? plan.thresholds.first
        : BudgetPlan.defaultThresholds.first;
    return limit > 0 && BigInt.from(used) * BigInt.from(100) >= BigInt.from(near) * BigInt.from(limit)
        ? BudgetStatus.near
        : BudgetStatus.ok;
  }

  static int _daysLeft(Period p, LocalDate today) {
    if (!today.isBefore(p.endExclusive)) return 0;
    final from = today.isBefore(p.start) ? p.start : today;
    return p.endExclusive.epochDay - from.epochDay;
  }

  /// Category budgets share a group with the overall when period and basis settings match; only then
  /// are they compared or added together (PLAN 2.2, 5.6).
  bool _sameGroup(Budget a, Budget b) {
    final x = planOf(a), y = planOf(b);
    return x.kind == y.kind &&
        x.basis == y.basis &&
        (x.kind == BudgetPeriodKind.weekly ? x.weekStartDay == y.weekStartDay : x.monthStartDay == y.monthStartDay);
  }

  /// "Total of category budgets" when there is no overall budget: only when every category budget is in
  /// one group (never adds different periods or bases); null otherwise.
  BudgetSummary? _impliedTotal(Period Function(Budget) periodFor, LocalDate today) {
    if (_overall != null || _categoryBudgets.isEmpty) return null;
    final first = _categoryBudgets.first;
    if (!_categoryBudgets.every((b) => _sameGroup(first, b))) return null;
    final p = periodFor(first);
    final lines = [for (final b in _categoryBudgets) summaryFor(b, p, today)];
    final anyUnavailable = lines.any((l) => l.used == null);
    final limit = lines.fold<int>(0, (s, l) => s + l.limit);
    final used = anyUnavailable ? null : lines.fold<int>(0, (s, l) => s + l.used!);
    final plan = planOf(first);
    return BudgetSummary(
      budgetId: LedgerView.impliedTotal,
      label: LedgerView.totalBudget,
      categoryId: null,
      kind: plan.kind,
      basis: plan.basis,
      period: p,
      periodKey: periodKey(first, p),
      limit: limit,
      carried: lines.fold<int>(0, (s, l) => s + l.carried),
      used: used,
      status: _status(const BudgetPlan.legacy(LedgerView.impliedTotal), limit, used),
      daysLeft: _daysLeft(p, today),
      alertsOn: false,
      firedThresholds: const [],
    );
  }

  /// Every budget's period containing [date], overall (or implied total) first, then categories in order.
  List<BudgetSummary> summaries(LocalDate date) {
    if (_budgets.isEmpty) return const [];
    final overall = _overall;
    return [
      if (overall != null) summaryFor(overall, periodOf(overall, date), date),
      ?_impliedTotal((b) => periodOf(b, date), date),
      for (final b in _categoryBudgets) summaryFor(b, periodOf(b, date), date),
    ];
  }

  /// Resolve an ordinary YearMonth route with this budget's period/basis, including the implied total.
  /// Missing, weekly or incompatible implied groups have no monthly detail; unavailable spending stays null.
  BudgetDetail? monthlyDetail(String id, YearMonth month, LocalDate today) {
    final b = budget(id);
    Period periodFor(Budget value) => periodForKey(value, '${month.key}')!;
    if (b != null) {
      if (planOf(b).kind != BudgetPeriodKind.monthly) return null;
      final period = periodFor(b);
      return BudgetDetail(summaryFor(b, period, today), entries(b, period));
    }
    if (id != LedgerView.impliedTotal ||
        _categoryBudgets.isEmpty ||
        planOf(_categoryBudgets.first).kind != BudgetPeriodKind.monthly) {
      return null;
    }
    final summary = _impliedTotal(periodFor, today);
    if (summary == null) return null;
    return BudgetDetail(
      summary,
      summary.used == null
          ? null
          : [
              for (final category in _categoryBudgets) ...entries(category, summary.period)!,
            ],
    );
  }

  /// Exact route encodings only. Dates, kind and configured week start are checked by periodForKey.
  static String? routePeriodKey(String value) {
    if (RegExp(r'^\d{4}-\d{2}$').hasMatch(value)) {
      return value.replaceFirst('-', '');
    }
    return RegExp(r'^(\d{6}|\d{8})$').hasMatch(value) ? value : null;
  }

  /// Canonical weekly drill-down, plus the existing monthly formats and implied monthly Total.
  /// Never normalize an invalid date/week start or reinterpret a weekly key as a calendar month.
  BudgetDetail? detailForKey(String id, String key, LocalDate today) {
    final canonical = routePeriodKey(key);
    if (canonical == null) return null;
    final b = budget(id);
    if (b != null) {
      final period = periodForKey(b, canonical);
      if (period == null) return null;
      return BudgetDetail(summaryFor(b, period, today), entries(b, period));
    }
    if (id != LedgerView.impliedTotal || canonical.length != 6) return null;
    try {
      return monthlyDetail(
        id,
        YearMonth(
          int.parse(canonical.substring(0, 4)),
          int.parse(canonical.substring(4)),
        ),
        today,
      );
    } on ArgumentError {
      return null;
    }
  }

  /// Every budget period overlapping [range] (Monthly review, F4): a weekly budget gives several rows.
  /// [today] sets days left. No implied total (periods may differ).
  List<BudgetSummary> summariesOverlapping(Period range, LocalDate today) {
    final out = <BudgetSummary>[];
    for (final b in [?_overall, ..._categoryBudgets]) {
      var p = periodOf(b, range.start);
      while (p.start.isBefore(range.endExclusive)) {
        out.add(summaryFor(b, p, today));
        p = nextPeriod(b, p);
      }
    }
    return out;
  }

  /// Past periods of [b] before the one containing [today], newest first (PLAN 2.8).
  List<BudgetSummary> history(Budget b, LocalDate today, {int count = 12}) {
    final out = <BudgetSummary>[];
    var p = previousPeriod(b, periodOf(b, today));
    for (var i = 0; i < count; i++) {
      out.add(summaryFor(b, p, today));
      p = previousPeriod(b, p);
    }
    return out;
  }

  /// How far same-period category limits exceed the overall in the period containing [date] (setup
  /// warning, PLAN 2.1); 0 when they do not or there is no overall.
  int categoryExcess(LocalDate date) {
    final overall = _overall;
    if (overall == null) return 0;
    final p = periodOf(overall, date);
    final sum = _categoryBudgets.where((b) => _sameGroup(overall, b)).fold<int>(0, (s, b) => s + baseLimit(b, p));
    final excess = sum - baseLimit(overall, p);
    return excess > 0 ? excess : 0;
  }

  // ---- Alerts (PLAN 2.7, 5.5) ----

  /// Thresholds newly crossed in the current period of each budget with alerts on. Never for past periods;
  /// each threshold at most once per budget per period (a mark exists → no repeat, even after dropping under).
  List<BudgetMark> newMarks(LocalDate today) {
    final out = <BudgetMark>[];
    for (final b in _budgets) {
      final plan = planOf(b);
      if (!plan.alertsOn) continue;
      final s = summaryFor(b, periodOf(b, today), today);
      final u = s.used;
      if (u == null) continue;
      for (final t in plan.thresholds) {
        final crossed = s.limit > 0 ? u * 100 >= t * s.limit : u > 0;
        final mark = BudgetMark(b.id, s.period.start, t);
        if (crossed && !inputs.marks.contains(mark)) out.add(mark);
      }
    }
    return out;
  }

  // ---- Guided setup (PLAN 2.9) ----

  /// The last [count] full calendar months before [today]'s month, oldest first.
  static List<YearMonth> lastFullMonths(LocalDate today, {int count = 3}) {
    final current = YearMonth.from(today);
    return [for (var i = count; i >= 1; i--) current.minusMonths(i)];
  }

  /// Suggested limit from spending in [months] (calendar months) on [basis]. Rounds up to ₹100 per category
  /// and ₹500 for the overall (G). Null when the basis is unavailable or [months] is empty.
  BudgetSuggestion? suggest(
    String? categoryId,
    List<YearMonth> months, {
    BudgetBasis basis = BudgetBasis.personalShare,
  }) {
    final all = _expenses(basis);
    if (all == null || months.isEmpty) return null;
    final ordered = [...months]..sort();
    final perMonth = [
      for (final m in ordered)
        all
            .where((e) => YearMonth.from(e.date) == m && _inCategory(e.categoryId, categoryId))
            .fold<int>(0, (s, e) => s + e.amount),
    ];
    final total = perMonth.fold<int>(0, (s, v) => s + v);
    final average = (total + perMonth.length ~/ 2) ~/ perMonth.length;
    final step = categoryId == null ? 50000 : 10000;
    final suggested = average <= 0 ? 0 : ((average + step - 1) ~/ step) * step;
    return BudgetSuggestion(
      categoryId,
      ordered,
      perMonth,
      average,
      perMonth.reduce((a, b) => a < b ? a : b),
      perMonth.reduce((a, b) => a > b ? a : b),
      suggested,
    );
  }

  static String _two(int v) => v.toString().padLeft(2, '0');
}
