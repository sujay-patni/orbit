/// java.time semantics Orbit relies on: calendar dates without a clock, months that clamp the day
/// (31 Jan + 1 month = 28/29 Feb), ISO weekdays (1 = Monday) and the device's local zone for
/// epoch-millisecond timestamps in the current local time zone.
library;

const monday = 1, tuesday = 2, wednesday = 3, thursday = 4, friday = 5, saturday = 6, sunday = 7;

bool _isLeap(int y) => (y % 4 == 0 && y % 100 != 0) || y % 400 == 0;

int lengthOfMonth(int year, int month) => _monthLength(year, month);

int _monthLength(int year, int month) =>
    const [31, 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31][month - 1] + (month == 2 && _isLeap(year) ? 1 : 0);

/// A calendar date (java.time.LocalDate).
class LocalDate implements Comparable<LocalDate> {
  LocalDate(this.year, this.month, this.day) {
    if (month < 1 || month > 12 || day < 1 || day > lengthOfMonth(year, month)) {
      throw ArgumentError('Invalid date $year-$month-$day');
    }
  }

  final int year, month, day;

  /// Days since 1970-01-01.
  factory LocalDate.ofEpochDay(int epochDay) {
    final d = DateTime.utc(1970, 1, 1).add(Duration(days: epochDay));
    return LocalDate(d.year, d.month, d.day);
  }

  /// The local calendar date of an epoch-millisecond timestamp.
  factory LocalDate.fromEpochMs(int ms) {
    final d = DateTime.fromMillisecondsSinceEpoch(ms);
    return LocalDate(d.year, d.month, d.day);
  }

  factory LocalDate.fromDateTime(DateTime d) => LocalDate(d.year, d.month, d.day);

  /// ISO yyyy-MM-dd (LocalDate.parse). Throws FormatException.
  factory LocalDate.parse(String s) {
    final m = RegExp(r'^(\d{4})-(\d{2})-(\d{2})$').firstMatch(s);
    if (m == null) throw FormatException('Not an ISO date', s);
    try {
      return LocalDate(int.parse(m[1]!), int.parse(m[2]!), int.parse(m[3]!));
    } on ArgumentError {
      throw FormatException('Not a valid date', s);
    }
  }

  static LocalDate today() => LocalDate.fromDateTime(DateTime.now());

  int get epochDay => DateTime.utc(year, month, day).difference(DateTime.utc(1970, 1, 1)).inDays;

  /// ISO day of week, 1 = Monday ... 7 = Sunday.
  int get dayOfWeek => DateTime.utc(year, month, day).weekday;
  bool get isWeekend => dayOfWeek == saturday || dayOfWeek == sunday;
  int get lengthOfMonthValue => lengthOfMonth(year, month);
  YearMonth get yearMonth => YearMonth(year, month);

  LocalDate plusDays(int n) => n == 0 ? this : LocalDate.ofEpochDay(epochDay + n);
  LocalDate minusDays(int n) => plusDays(-n);
  LocalDate plusWeeks(int n) => plusDays(7 * n);

  LocalDate plusMonths(int n) {
    final ym = YearMonth(year, month).plusMonths(n);
    return ym.atDay(day.clamp(1, ym.lengthOfMonth));
  }

  LocalDate minusMonths(int n) => plusMonths(-n);
  LocalDate plusYears(int n) => plusMonths(12 * n);
  LocalDate withDayOfMonth(int d) => LocalDate(year, month, d);
  LocalDate lastDayOfMonth() => LocalDate(year, month, lengthOfMonthValue);
  LocalDate firstDayOfMonth() => LocalDate(year, month, 1);

  /// TemporalAdjusters.next(dow): strictly after.
  LocalDate next(int dow) => plusDays(((dow - dayOfWeek + 6) % 7) + 1);

  /// TemporalAdjusters.previous(dow): strictly before.
  LocalDate previous(int dow) => minusDays(((dayOfWeek - dow + 6) % 7) + 1);

  LocalDate nextOrSame(int dow) => plusDays((dow - dayOfWeek + 7) % 7);
  LocalDate previousOrSame(int dow) => minusDays((dayOfWeek - dow + 7) % 7);

  bool isBefore(LocalDate o) => compareTo(o) < 0;
  bool isAfter(LocalDate o) => compareTo(o) > 0;

  /// Local midnight as epoch milliseconds (LocalDate.atStartOfDay(zone)).
  int get startOfDayEpochMs => DateTime(year, month, day).millisecondsSinceEpoch;

  DateTime toDateTime() => DateTime(year, month, day);

  @override
  int compareTo(LocalDate o) => year != o.year
      ? year - o.year
      : month != o.month
      ? month - o.month
      : day - o.day;
  @override
  bool operator ==(Object other) =>
      other is LocalDate && other.year == year && other.month == month && other.day == day;
  @override
  int get hashCode => Object.hash(year, month, day);

  /// ISO yyyy-MM-dd (LocalDate.toString()).
  @override
  String toString() => '${year.toString().padLeft(4, '0')}-${_two(month)}-${_two(day)}';
}

LocalDate maxDate(LocalDate a, LocalDate b) => a.isBefore(b) ? b : a;
LocalDate minDate(LocalDate a, LocalDate b) => a.isBefore(b) ? a : b;

/// java.time.YearMonth.
class YearMonth implements Comparable<YearMonth> {
  YearMonth(this.year, this.month) {
    if (month < 1 || month > 12) throw ArgumentError('Invalid month $month');
  }

  final int year, month;

  factory YearMonth.from(LocalDate d) => YearMonth(d.year, d.month);

  /// yyyy-MM.
  factory YearMonth.parse(String s) {
    final m = RegExp(r'^(\d{4})-(\d{2})$').firstMatch(s);
    if (m == null) throw FormatException('Not a year-month', s);
    return YearMonth(int.parse(m[1]!), int.parse(m[2]!));
  }

  int get lengthOfMonth => _lengthOf(year, month);
  static int _lengthOf(int y, int m) => _monthLength(y, m);

  YearMonth plusMonths(int n) {
    final total = year * 12 + (month - 1) + n;
    return YearMonth(total ~/ 12 - (total < 0 && total % 12 != 0 ? 1 : 0), total % 12 + 1);
  }

  YearMonth minusMonths(int n) => plusMonths(-n);
  LocalDate atDay(int d) => LocalDate(year, month, d);
  LocalDate atEndOfMonth() => LocalDate(year, month, lengthOfMonth);

  /// yyyyMM as an int (budget period keys).
  int get key => year * 100 + month;

  bool isBefore(YearMonth o) => compareTo(o) < 0;
  bool isAfter(YearMonth o) => compareTo(o) > 0;

  @override
  int compareTo(YearMonth o) => year != o.year ? year - o.year : month - o.month;
  @override
  bool operator ==(Object other) => other is YearMonth && other.year == year && other.month == month;
  @override
  int get hashCode => Object.hash(year, month);
  @override
  String toString() => '${year.toString().padLeft(4, '0')}-${_two(month)}';
}

String _two(int v) => v.toString().padLeft(2, '0');

/// Local date-time arithmetic on epoch milliseconds.
/// The clock time is kept; month steps clamp the day like java.time.
extension LocalTime on DateTime {
  DateTime plusMonthsClamped(int n) {
    final ym = YearMonth(year, month).plusMonths(n);
    final d = day.clamp(1, ym.lengthOfMonth);
    return DateTime(ym.year, ym.month, d, hour, minute, second, millisecond, microsecond);
  }

  DateTime plusDaysLocal(int n) => DateTime(year, month, day + n, hour, minute, second, millisecond, microsecond);
  DateTime withDayLocal(int d) => DateTime(year, month, d, hour, minute, second, millisecond, microsecond);
  LocalDate get localDate => LocalDate(year, month, day);
}

DateTime localDateTimeOf(int epochMs) => DateTime.fromMillisecondsSinceEpoch(epochMs);
