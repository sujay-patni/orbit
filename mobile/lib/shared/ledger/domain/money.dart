import 'package:orbit/core/utils/dates.dart';
import 'package:orbit/core/utils/exact_decimal.dart';
import 'package:orbit/shared/ledger/domain/models.dart';
import 'package:uuid/uuid.dart';

export 'package:orbit/core/utils/amount_expression.dart' show minorToInput;

const _uuid = Uuid();
String newId() => _uuid.v4();

/// Balance of every account, in that account's own currency (minor units).
Map<String, int> balances(Iterable<Tx> txs) {
  final m = <String, int>{};
  void add(String? id, int v) {
    if (id != null) m[id] = (m[id] ?? 0) + v;
  }

  for (final t in txs) {
    switch (t.type) {
      case TxType.income:
        add(t.accountId, t.amount);
      case TxType.expense:
        add(t.accountId, -t.amount);
      default:
        add(t.accountId, -t.amount);
        add(t.toAccountId, t.toAmount ?? t.amount);
    }
  }
  return m;
}

extension TxEffects on Tx {
  /// Change this transaction makes to one account's balance.
  int effectOn(String account) => switch (type) {
    TxType.income => accountId == account ? amount : 0,
    TxType.expense => accountId == account ? -amount : 0,
    _ => (accountId == account ? -amount : 0) + (toAccountId == account ? toAmount ?? amount : 0),
  };
}

/// Deposit/withdrawal follow entry direction; a refund stays a negative withdrawal.
(int deposit, int withdrawal) accountFlows(Iterable<Tx> txs, String accountId) {
  var deposit = 0, withdrawal = 0;
  for (final t in txs) {
    switch (t.type) {
      case TxType.income:
        if (t.accountId == accountId) deposit += t.amount;
      case TxType.expense:
        if (t.accountId == accountId) withdrawal += t.amount;
      case TxType.transfer:
        if (t.accountId == accountId) withdrawal += t.amount;
        if (t.toAccountId == accountId) deposit += t.toAmount ?? t.amount;
    }
  }
  return (deposit, withdrawal);
}

String symbol(String code) => switch (code) {
  'INR' => '₹',
  'USD' => r'$',
  'EUR' => '€',
  'GBP' => '£',
  _ => '$code ',
};

/// Indian digit grouping of a non-negative integer: 1,23,45,678.
String groupIndian(int whole) {
  final s = whole.toString();
  if (s.length <= 3) return s;
  final last3 = s.substring(s.length - 3);
  var rest = s.substring(0, s.length - 3);
  final parts = <String>[];
  while (rest.length > 2) {
    parts.insert(0, rest.substring(rest.length - 2));
    rest = rest.substring(0, rest.length - 2);
  }
  if (rest.isNotEmpty) parts.insert(0, rest);
  return '${parts.join(',')},$last3';
}

/// ₹1,23,456.00 — Indian digit grouping, always two decimals.
String money(int minor, [String code = 'INR']) {
  final a = minor.abs();
  final body = '${groupIndian(a ~/ 100)}.${(a % 100).toString().padLeft(2, '0')}';
  return '${minor < 0 ? '−' : ''}${symbol(code)}$body';
}

/// Short form for charts: ₹1.2L, ₹3.4Cr, ₹12k.
String moneyShort(int minor, [String code = 'INR']) {
  final cs = symbol(code);
  final a = minor.abs() / 100.0;
  final s = minor < 0 ? '−' : '';
  if (a >= 1e7) return '$s$cs${(a / 1e7).toStringAsFixed(1)}Cr';
  if (a >= 1e5) return '$s$cs${(a / 1e5).toStringAsFixed(1)}L';
  if (a >= 1e3) return '$s$cs${(a / 1e3).toStringAsFixed(0)}k';
  return '$s$cs${a.toStringAsFixed(0)}';
}

/// Display the magnitude and use colour to indicate the sign.
String moneyAbs(int minor, [String code = 'INR']) => money(minor.abs(), code);

/// Parses "1,234.5" into minor units; null when not a positive number.
int? parseMoney(String s) {
  final d = ExactDecimal.tryParse(s.replaceAll(',', '').trim());
  if (d == null || d.signum <= 0) return null;
  return d.movePointRight(2).setScale(0, Rounding.halfUp).toBigIntExact().toInt();
}

/// Split every monetary leg; the reference puts the remainder in the first installment.
List<Tx> installmentParts(Tx t, int months, {String? splitId}) {
  if (months <= 1) throw ArgumentError('months must be > 1');
  final split = splitId ?? newId();
  final start = localDateTimeOf(t.date);
  int part(int total, int index) {
    final each = total ~/ months;
    return index == 1 ? total - each * (months - 1) : each;
  }

  final originalMinor = t.originalAmount == null
      ? null
      : ExactDecimal.fromDouble(t.originalAmount!).movePointRight(2).setScale(0, Rounding.halfUp).toIntExact();
  return [
    for (var index = 1; index <= months; index++)
      t.copyWith(
        id: index == 1 ? t.id : newId(),
        date: start.plusMonthsClamped(index - 1).millisecondsSinceEpoch,
        amount: part(t.amount, index),
        toAmount: t.toAmount == null ? null : part(t.toAmount!, index),
        originalAmount: originalMinor == null ? null : part(originalMinor, index) / 100.0,
        splitId: split,
        splitPart: index,
        splitTotal: months,
      ),
  ];
}

/// First valid repeat day; the reference posts generated entries at local midnight.
int firstOccurrence(int epoch, String frequency) {
  var day = LocalDate.fromEpochMs(epoch);
  if (frequency == Frequency.weekdays && day.isWeekend) {
    day = day.next(monday);
  } else if (frequency == Frequency.weekend && !day.isWeekend) {
    day = day.next(saturday);
  } else if (frequency == Frequency.monthEnd) {
    day = day.lastDayOfMonth();
  }
  return day.startOfDayEpochMs;
}

/// Moves a recurring date forward by one repeat.
int nextOccurrence(int epoch, String frequency) {
  final d = localDateTimeOf(epoch);
  bool weekend(DateTime x) => x.weekday == DateTime.saturday || x.weekday == DateTime.sunday;
  DateTime firstFrom(DateTime start, bool Function(DateTime) ok) {
    var x = start;
    while (!ok(x)) {
      x = x.plusDaysLocal(1);
    }
    return x;
  }

  final next = switch (frequency) {
    Frequency.daily => d.plusDaysLocal(1),
    Frequency.weekdays => firstFrom(d.plusDaysLocal(1), (x) => !weekend(x)),
    Frequency.weekend => firstFrom(d.plusDaysLocal(1), weekend),
    Frequency.weekly => d.plusDaysLocal(7),
    Frequency.biweekly => d.plusDaysLocal(14),
    Frequency.fourweekly => d.plusDaysLocal(28),
    Frequency.monthEnd => () {
      final m = d.plusMonthsClamped(1);
      return m.withDayLocal(lengthOfMonth(m.year, m.month));
    }(),
    Frequency.bimonthly => d.plusMonthsClamped(2),
    Frequency.quarterly => d.plusMonthsClamped(3),
    Frequency.fourmonthly => d.plusMonthsClamped(4),
    Frequency.halfyearly => d.plusMonthsClamped(6),
    Frequency.yearly => d.plusMonthsClamped(12),
    _ => d.plusMonthsClamped(1),
  };
  return next.millisecondsSinceEpoch;
}
