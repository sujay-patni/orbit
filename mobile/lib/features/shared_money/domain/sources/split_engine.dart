/// Pure split engine for shared bills (0.6 F4 PLAN §4). No database, no clock, integer minor units only.
///
/// Turns a bill total and a split method into one exact share per participant, `Σ shares = total`, each ≥ 0.
///
/// **Rounding rule (largest remainder).** For [SplitMethod.equal], [SplitMethod.percent] and
/// [SplitMethod.shares] each person's exact share is the rational `total × wᵢ / W` (equal: wᵢ = 1, W = n;
/// percent: basis points, W = 10 000; shares: the share counts, W = their sum). Everyone first gets the
/// floor. The few leftover minor units are then handed out one at a time to the largest fractional remainders;
/// ties go to the earlier participant in display order — **You** are listed first when included, so you take
/// the first leftover unit. Example: 100.00 split equally among 3 → 33.34 (You), 33.33, 33.33.
///
/// [SplitMethod.exact] takes each amount as typed; they must add up to the total exactly.
/// The same input always gives the same output.
library;

import 'package:orbit/core/utils/preconditions.dart';

enum SplitMethod {
  equal('equal'),
  exact('exact'),
  percent('percent'),
  shares('shares');

  const SplitMethod(this.code);
  final String code;
  static SplitMethod of(String code) =>
      values.firstWhere((v) => v.code == code, orElse: () => throw FormatException('Unknown split method $code'));
}

abstract final class SplitEngine {
  /// 100.00 % in basis points.
  static const fullPercent = 10000;

  /// Largest total the engine accepts, so `total × weight` can never overflow a 64-bit integer for any
  /// percent input and for share counts up to [maxShareCount].
  static const maxTotal = 900000000000000; // 9 × 10¹⁴ minor units.
  static const maxShareCount = 10000;

  static const tooLarge = 'This amount is too large to split.';

  /// One share per entry of [inputs] (same order). [inputs]: ignored for equal (pass anything, e.g. 1 each);
  /// minor units for exact; basis points for percent; whole share counts for shares.
  /// Throws [RuleViolation] with a plain message when the input does not describe a valid split.
  static List<int> split(int total, SplitMethod method, List<int> inputs) {
    require(total > 0, 'Enter an amount.');
    require(total <= maxTotal, tooLarge);
    require(inputs.isNotEmpty, 'Choose who shares this bill.');
    switch (method) {
      case SplitMethod.equal:
        return largestRemainder(total, List.filled(inputs.length, 1));
      case SplitMethod.exact:
        require(inputs.every((v) => v >= 0), 'Amounts cannot be negative.');
        final left = exactLeft(total, inputs);
        require(left == 0, left > 0 ? 'Assign the rest of the amount.' : 'The amounts add up to more than the total.');
        return List.unmodifiable(inputs);
      case SplitMethod.percent:
        require(inputs.every((v) => v >= 0 && v <= fullPercent), 'Percentages must be between 0 and 100.');
        final sum = inputs.fold(0, (a, b) => a + b);
        require(sum == fullPercent, 'Percentages must add up to 100%.');
        return largestRemainder(total, inputs);
      case SplitMethod.shares:
        require(inputs.every((v) => v >= 1), 'Give everyone at least 1 share, or leave them out.');
        require(inputs.every((v) => v <= maxShareCount), 'Use fewer shares.');
        return largestRemainder(total, inputs);
    }
  }

  /// Exact split: what is still unassigned (negative = too much). Saturates instead of overflowing.
  static int exactLeft(int total, List<int> amounts) {
    var left = total;
    for (final a in amounts) {
      if (a > maxTotal) return -maxTotal;
      left -= a;
      if (left < -maxTotal) return -maxTotal;
    }
    return left;
  }

  /// Percent split: basis points still unassigned (negative = too much).
  static int percentLeft(List<int> basisPoints) => fullPercent - basisPoints.fold(0, (a, b) => a + b);

  /// Whether an equal split leaves someone with nothing (total smaller than the number of people).
  static bool equalHasZero(int total, int people) => people > 0 && total < people;

  /// Largest-remainder apportionment of [total] by non-negative [weights] (Σ weights > 0). See the library doc.
  static List<int> largestRemainder(int total, List<int> weights) {
    require(total >= 0 && total <= maxTotal, tooLarge);
    require(weights.isNotEmpty && weights.every((w) => w >= 0), 'Choose who shares this bill.');
    final sum = weights.fold(0, (a, b) => a + b);
    require(sum > 0, 'Choose who shares this bill.');
    final floors = List<int>.filled(weights.length, 0);
    final remainders = List<int>.filled(weights.length, 0);
    var given = 0;
    for (var i = 0; i < weights.length; i++) {
      final product = _multiplyExact(total, weights[i]);
      floors[i] = product ~/ sum;
      remainders[i] = product % sum;
      given += floors[i];
    }
    final order = List<int>.generate(weights.length, (i) => i)
      ..sort((a, b) {
        final byRemainder = remainders[b].compareTo(remainders[a]);
        return byRemainder != 0 ? byRemainder : a.compareTo(b);
      });
    var left = total - given; // 0 ≤ left < number of people with a fractional part.
    for (final i in order) {
      if (left == 0) break;
      if (remainders[i] == 0) continue;
      floors[i]++;
      left--;
    }
    assert(left == 0, 'largest remainder must hand out every unit');
    return List.unmodifiable(floors);
  }

  /// Parses a typed percentage with up to two decimals ("33.33", "50", "12.5") into basis points.
  /// Null when the text is not such a number.
  static int? percentToBasisPoints(String text) {
    final m = RegExp(r'^\s*(\d{1,3})(?:\.(\d{1,2}))?\s*%?\s*$').firstMatch(text);
    if (m == null) return null;
    final whole = int.parse(m.group(1)!);
    final fraction = (m.group(2) ?? '').padRight(2, '0');
    final value = whole * 100 + int.parse(fraction);
    return value > fullPercent ? null : value;
  }

  /// "33.33" for 3333 basis points; "50" for 5000.
  static String basisPointsText(int bp) {
    final whole = bp ~/ 100, fraction = bp % 100;
    return fraction == 0 ? '$whole' : '$whole.${fraction.toString().padLeft(2, '0').replaceFirst(RegExp(r'0$'), '')}';
  }

  static int _multiplyExact(int a, int b) {
    if (a == 0 || b == 0) return 0;
    final r = a * b;
    if (r ~/ b != a || (r < 0) != ((a < 0) != (b < 0))) throw RuleViolation(tooLarge);
    return r;
  }
}
