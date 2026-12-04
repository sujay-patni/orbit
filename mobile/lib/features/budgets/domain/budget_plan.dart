import 'dart:collection';

import 'package:orbit/core/utils/dates.dart';

/// Monthly (default) or Weekly (PLAN 2.2).
enum BudgetPeriodKind { monthly, weekly }

/// What counts as spending (PLAN 2.3): the full ledger entries, or the user's personal share.
enum BudgetBasis { ledger, personalShare }

/// The extra settings of one budget, stored as `plan:<budgetId>` in `budget_records` (PLAN 5.1, 5.3).
///
/// A budget without a plan is a legacy budget: app-wide Monthly Start Date, Ledger basis, no rollover,
/// no alerts. Monthly amounts stay in the core `budgets` table; weekly amounts live here.
class BudgetPlan {
  const BudgetPlan({
    required this.budgetId,
    this.kind = BudgetPeriodKind.monthly,
    this.monthStartDay,
    this.weekStartDay = monday,
    this.basis = BudgetBasis.personalShare,
    this.carryUnused = false,
    this.carryOverspend = false,
    this.rolloverFrom,
    this.alertsOn = false,
    this.thresholds = defaultThresholds,
    this.notify = false,
    this.weekAmounts = const {},
  });

  /// The plan an existing budget gets when one setting is first changed: today's behaviour.
  const BudgetPlan.legacy(this.budgetId)
    : kind = BudgetPeriodKind.monthly,
      monthStartDay = null,
      weekStartDay = monday,
      basis = BudgetBasis.ledger,
      carryUnused = false,
      carryOverspend = false,
      rolloverFrom = null,
      alertsOn = false,
      thresholds = defaultThresholds,
      notify = false,
      weekAmounts = const {};

  /// A budget made in 0.5: calendar month (E1), Personal share (PLAN 2.3).
  const BudgetPlan.forNewBudget(this.budgetId, {this.kind = BudgetPeriodKind.monthly, this.weekStartDay = monday})
    : monthStartDay = 1,
      basis = BudgetBasis.personalShare,
      carryUnused = false,
      carryOverspend = false,
      rolloverFrom = null,
      alertsOn = false,
      thresholds = defaultThresholds,
      notify = false,
      weekAmounts = const {};

  static const defaultThresholds = [80, 100];

  final String budgetId;
  final BudgetPeriodKind kind;

  /// Monthly only: 1–31 (short months clamp); null = follow the app-wide Monthly Start Date and its weekend rule.
  final int? monthStartDay;

  /// Weekly only: first day of the week, 1 = Monday … 7 = Sunday.
  final int weekStartDay;
  final BudgetBasis basis;
  final bool carryUnused, carryOverspend;

  /// Start of the first period that rollover applies to; null while both switches are off.
  final LocalDate? rolloverFrom;
  final bool alertsOn;

  /// Percent thresholds, ascending, 1–1000.
  final List<int> thresholds;

  /// Opt-in Android notification (B2); in-app marks are always shown when [alertsOn].
  final bool notify;

  /// Weekly amounts by week start; the amount of a week is the row with the latest start on or before it,
  /// else the budget's base amount.
  final Map<LocalDate, int> weekAmounts;

  bool get rollover => carryUnused || carryOverspend;

  BudgetPlan copyWith({
    BudgetPeriodKind? kind,
    Object? monthStartDay = _absent,
    int? weekStartDay,
    BudgetBasis? basis,
    bool? carryUnused,
    bool? carryOverspend,
    Object? rolloverFrom = _absent,
    bool? alertsOn,
    List<int>? thresholds,
    bool? notify,
    Map<LocalDate, int>? weekAmounts,
  }) => BudgetPlan(
    budgetId: budgetId,
    kind: kind ?? this.kind,
    monthStartDay: monthStartDay == _absent ? this.monthStartDay : monthStartDay as int?,
    weekStartDay: weekStartDay ?? this.weekStartDay,
    basis: basis ?? this.basis,
    carryUnused: carryUnused ?? this.carryUnused,
    carryOverspend: carryOverspend ?? this.carryOverspend,
    rolloverFrom: rolloverFrom == _absent ? this.rolloverFrom : rolloverFrom as LocalDate?,
    alertsOn: alertsOn ?? this.alertsOn,
    thresholds: thresholds ?? this.thresholds,
    notify: notify ?? this.notify,
    weekAmounts: weekAmounts ?? this.weekAmounts,
  );

  /// Weekly amount for the week starting [weekStart].
  int weekAmountFor(LocalDate weekStart, int baseAmount) {
    final rows = SplayTreeMap<LocalDate, int>.from(weekAmounts);
    final key = rows.lastKeyBefore(weekStart.plusDays(1));
    return key == null ? baseAmount : rows[key]!;
  }

  /// "This period only": [weekStart] gets [value]; the next week keeps the amount it had.
  BudgetPlan withWeekAmount(LocalDate weekStart, int value, int baseAmount) {
    final rows = SplayTreeMap<LocalDate, int>.from(weekAmounts);
    final next = weekStart.plusWeeks(1);
    if (!rows.containsKey(next)) rows[next] = weekAmountFor(next, baseAmount);
    rows[weekStart] = value;
    return copyWith(weekAmounts: rows);
  }

  /// "From next period on": weeks after [thisWeek] get [value]; later weeks set on their own keep theirs.
  BudgetPlan withWeekDefault(LocalDate thisWeek, int value, int baseAmount) {
    final rows = SplayTreeMap<LocalDate, int>.from(weekAmounts);
    final old = rows.isEmpty ? baseAmount : rows[rows.lastKey()]!;
    final next = thisWeek.plusWeeks(1);
    rows[next] = value;
    for (final k in rows.keys.where((k) => k.isAfter(next) && rows[k] == old).toList()) {
      rows[k] = value;
    }
    return copyWith(weekAmounts: rows);
  }

  Map<String, Object?> toJson() => {
    'v': 1,
    'budgetId': budgetId,
    'kind': kind.name,
    if (monthStartDay != null) 'monthStartDay': monthStartDay,
    'weekStartDay': weekStartDay,
    'basis': basis.name,
    'carryUnused': carryUnused,
    'carryOverspend': carryOverspend,
    if (rolloverFrom != null) 'rolloverFrom': rolloverFrom.toString(),
    'alertsOn': alertsOn,
    'thresholds': thresholds,
    'notify': notify,
    'weekAmounts': {
      for (final e in SplayTreeMap<LocalDate, int>.from(weekAmounts).entries) e.key.toString(): e.value,
    },
  };

  /// Strict: anything unexpected throws [FormatException] (a damaged backup section is a blocking finding).
  static BudgetPlan fromJson(Object? json) {
    if (json is! Map) throw const FormatException('Budget settings are not an object.');
    T field<T>(String name) {
      final v = json[name];
      if (v is! T) throw FormatException('Budget settings field "$name" is missing or wrong.');
      return v;
    }

    if (json['v'] != 1) throw const FormatException('Unknown budget settings version.');
    final id = field<String>('budgetId');
    if (id.isEmpty) throw const FormatException('Budget settings have no budget.');
    final kind =
        BudgetPeriodKind.values.where((k) => k.name == json['kind']).firstOrNull ??
        (throw const FormatException('Unknown budget period kind.'));
    final basis =
        BudgetBasis.values.where((b) => b.name == json['basis']).firstOrNull ??
        (throw const FormatException('Unknown budget basis.'));
    final startDay = json['monthStartDay'];
    if (startDay != null && (startDay is! int || startDay < 1 || startDay > 31)) {
      throw const FormatException('Budget month start day must be 1–31.');
    }
    final weekStart = field<int>('weekStartDay');
    if (weekStart < 1 || weekStart > 7) throw const FormatException('Budget week start must be 1–7.');
    final rawThresholds = field<List<Object?>>('thresholds');
    final thresholds = <int>[];
    for (final t in rawThresholds) {
      if (t is! int || t < 1 || t > 1000) throw const FormatException('Budget alert thresholds must be 1–1000%.');
      thresholds.add(t);
    }
    if (thresholds.toSet().length != thresholds.length) {
      throw const FormatException('Duplicate budget alert threshold.');
    }
    thresholds.sort();
    final rawWeeks = field<Map<Object?, Object?>>('weekAmounts');
    final weeks = <LocalDate, int>{};
    for (final e in rawWeeks.entries) {
      final amount = e.value;
      if (e.key is! String || amount is! int || amount < 0) throw const FormatException('Bad weekly budget amount.');
      weeks[_parseDate(e.key as String)] = amount;
    }
    final from = json['rolloverFrom'];
    if (from != null && from is! String) throw const FormatException('Bad rollover start.');
    return BudgetPlan(
      budgetId: id,
      kind: kind,
      monthStartDay: startDay as int?,
      weekStartDay: weekStart,
      basis: basis,
      carryUnused: field<bool>('carryUnused'),
      carryOverspend: field<bool>('carryOverspend'),
      rolloverFrom: from == null ? null : _parseDate(from as String),
      alertsOn: field<bool>('alertsOn'),
      thresholds: List.unmodifiable(thresholds),
      notify: field<bool>('notify'),
      weekAmounts: Map.unmodifiable(weeks),
    );
  }

  List<Object?> get _fields => [
    budgetId,
    kind,
    monthStartDay,
    weekStartDay,
    basis,
    carryUnused,
    carryOverspend,
    rolloverFrom,
    alertsOn,
    thresholds.join(','),
    notify,
    SplayTreeMap<LocalDate, int>.from(weekAmounts).entries.map((e) => '${e.key}=${e.value}').join(','),
  ];
  @override
  bool operator ==(Object other) => other is BudgetPlan && _listEq(other._fields, _fields);
  @override
  int get hashCode => Object.hashAll(_fields);
}

/// A fired alert: threshold [percent] of budget [budgetId] in the period starting [periodStart].
/// Stored as `mark:<budgetId>:<periodStart>:<percent>` (PLAN 5.3).
class BudgetMark {
  const BudgetMark(this.budgetId, this.periodStart, this.percent);
  final String budgetId;
  final LocalDate periodStart;
  final int percent;

  String get recordKey => BudgetRecordKeys.mark(budgetId, periodStart, percent);

  @override
  bool operator ==(Object other) =>
      other is BudgetMark && other.budgetId == budgetId && other.periodStart == periodStart && other.percent == percent;
  @override
  int get hashCode => Object.hash(budgetId, periodStart, percent);
  @override
  String toString() => recordKey;
}

/// Keys of `budget_records` rows.
abstract final class BudgetRecordKeys {
  static String plan(String budgetId) => 'plan:$budgetId';
  static String mark(String budgetId, LocalDate periodStart, int percent) => 'mark:$budgetId:$periodStart:$percent';

  /// Every key that belongs to [budgetId] starts with one of these (deleting a budget removes them all).
  static String markPrefix(String budgetId) => 'mark:$budgetId:';

  /// Parses a mark key; null for anything else. Budget ids may contain ':' so the date and percent are
  /// read from the end.
  static BudgetMark? parseMark(String key) {
    if (!key.startsWith('mark:')) return null;
    final rest = key.substring(5);
    final last = rest.lastIndexOf(':');
    if (last < 0) return null;
    final dateAt = rest.lastIndexOf(':', last - 1);
    if (dateAt <= 0) return null;
    final percent = int.tryParse(rest.substring(last + 1));
    final date = _tryDate(rest.substring(dateAt + 1, last));
    if (percent == null || percent < 1 || percent > 1000 || date == null) return null;
    return BudgetMark(rest.substring(0, dateAt), date, percent);
  }
}

LocalDate? _tryDate(String s) {
  try {
    return _parseDate(s);
  } on FormatException {
    return null;
  }
}

LocalDate _parseDate(String s) {
  final m = RegExp(r'^(\d{4})-(\d{2})-(\d{2})$').firstMatch(s);
  if (m == null) throw FormatException('Bad date "$s".');
  final y = int.parse(m[1]!), mo = int.parse(m[2]!), d = int.parse(m[3]!);
  if (mo < 1 || mo > 12 || d < 1 || d > lengthOfMonth(y, mo)) throw FormatException('Bad date "$s".');
  return LocalDate(y, mo, d);
}

const _absent = Object();

bool _listEq(List<Object?> a, List<Object?> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}
