import 'package:orbit/core/preferences/settings.dart';
import 'package:orbit/core/utils/dates.dart';

/// A date range [start, endExclusive).
class Period {
  const Period(this.start, this.endExclusive);
  final LocalDate start, endExclusive;

  LocalDate get endInclusive => endExclusive.minusDays(1);
  bool contains(LocalDate d) => !d.isBefore(start) && d.isBefore(endExclusive);
  bool containsEpoch(int epoch) => contains(LocalDate.fromEpochMs(epoch));
  int get startEpoch => start.startOfDayEpochMs;
  int get endEpoch => endExclusive.startOfDayEpochMs;

  @override
  bool operator ==(Object other) => other is Period && other.start == start && other.endExclusive == endExclusive;
  @override
  int get hashCode => Object.hash(start, endExclusive);
  @override
  String toString() => '$start..$endExclusive';
}

/// The start day in calendar month [ym], honouring the month start day and its weekend rule.
LocalDate monthStart(YearMonth ym, Settings s) {
  final d = ym.atDay(s.monthStartDay > ym.lengthOfMonth ? ym.lengthOfMonth : s.monthStartDay);
  if (!d.isWeekend) return d;
  return switch (s.monthStartWeekend) {
    Settings.weekendPrevFriday => d.previous(friday),
    Settings.weekendNextMonday => d.next(monday),
    _ => d,
  };
}

/// The monthly period labelled [ym]: start day 1–19 → the period starting in [ym];
/// start day 20–31 → the period ending in [ym].
Period monthPeriod(YearMonth ym, Settings s) => s.monthStartDay >= 20
    ? Period(monthStart(ym.minusMonths(1), s), monthStart(ym, s))
    : Period(monthStart(ym, s), monthStart(ym.plusMonths(1), s));

/// Which labelled month a date belongs to.
YearMonth monthOf(LocalDate d, Settings s) {
  final ym = YearMonth.from(d);
  return [ym, ym.minusMonths(1), ym.plusMonths(1)].firstWhere((m) => monthPeriod(m, s).contains(d));
}

Period yearPeriod(int year, Settings s) =>
    Period(monthPeriod(YearMonth(year, 1), s).start, monthPeriod(YearMonth(year, 12), s).endExclusive);

Period weekPeriod(LocalDate d, Settings s) {
  final start = d.previousOrSame(s.weekStart);
  return Period(start, start.plusDays(7));
}

/// Credit-card statement cycle containing [d]: day N to day N−1 of the next month (clamped).
Period cardCycle(LocalDate d, int settlementDay) {
  LocalDate dayIn(YearMonth ym) => ym.atDay(settlementDay.clamp(1, ym.lengthOfMonth));
  final ym = YearMonth.from(d);
  final start = d.isBefore(dayIn(ym)) ? dayIn(ym.minusMonths(1)) : dayIn(ym);
  return Period(start, dayIn(YearMonth.from(start).plusMonths(1)));
}

/// The card cycle labelled with month [ym]: the cycle that ends in that month.
Period cardCycleOfMonth(YearMonth ym, int settlementDay) {
  final beforeSettlement = ym.atDay(settlementDay.clamp(1, ym.lengthOfMonth)).minusDays(1);
  return cardCycle(maxDate(ym.atDay(1), beforeSettlement), settlementDay);
}

/// Month label of the card cycle containing [d]: the month its last day falls in.
YearMonth cardCycleMonth(LocalDate d, int settlementDay) =>
    YearMonth.from(cardCycle(d, settlementDay).endExclusive.minusDays(1));

/// Payment due date for [cycle]: the first payment day after it ends.
LocalDate cardDueDate(Period cycle, int paymentDay) {
  var ym = YearMonth.from(cycle.endExclusive);
  var due = ym.atDay(paymentDay.clamp(1, ym.lengthOfMonth));
  if (due.isBefore(cycle.endExclusive)) {
    ym = ym.plusMonths(1);
    due = ym.atDay(paymentDay.clamp(1, ym.lengthOfMonth));
  }
  return due;
}

/// Repeats reflect on their calendar date, regardless of the backup's stored clock time.
int recurringCutoff(int now, Settings s) {
  final today = LocalDate.fromEpochMs(now);
  return s.repeatTiming == Settings.repeatFirstOfMonth
      ? monthPeriod(monthOf(today, s), s).endEpoch - 1
      : today.plusDays(1).startOfDayEpochMs - 1;
}
