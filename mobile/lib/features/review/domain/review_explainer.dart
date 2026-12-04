import 'package:orbit/features/review/domain/merchant_key.dart';
import 'package:orbit/features/review/domain/monthly_review.dart';

/// D7: turns category totals into "What changed" items with fixed rules. Same input, same output.
abstract final class ReviewExplainer {
  /// A category must move by at least this much (minor units: ₹500)...
  static const minChange = 50000;

  /// ...and by at least this percentage of last month, or be new / gone and at least [minChange].
  static const minPercent = 15;
  static const maxLines = 5;

  /// "mostly" a payee only when one payee explains at least 1/[payeeShareDivisor] of the change.
  static const payeeShareDivisor = 2;

  /// [rows] are this month's categories with last month's totals; [previousLines] are last month's lines per
  /// category key. Largest change first; ties keep the label order.
  static List<ChangeLine> explain(List<CategoryRow> rows, Map<String, List<ReviewLine>> previousLines) {
    final out = <ChangeLine>[];
    for (final row in rows) {
      final kind = _kind(row.current, row.previous);
      if (kind == null) continue;
      final payee = _mostly(row.lines, previousLines[row.key] ?? const [], row.change);
      out.add(
        ChangeLine(
          categoryKey: row.key,
          label: row.label,
          kind: kind,
          current: row.current,
          previous: row.previous,
          percent: kind == ChangeKind.up || kind == ChangeKind.down ? _percent(row.change, row.previous) : null,
          payee: payee?.label,
          payeeCount: payee?.count ?? 0,
          payeeAmount: payee?.amount ?? 0,
          lines: kind == ChangeKind.gone ? (previousLines[row.key] ?? const []) : row.lines,
        ),
      );
    }
    final indexed = out.indexed.toList()
      ..sort((a, b) {
        final byChange = _absCompare(b.$2.change, a.$2.change);
        return byChange != 0 ? byChange : a.$1.compareTo(b.$1);
      });
    return [for (final e in indexed.take(maxLines)) e.$2];
  }

  static ChangeKind? _kind(int current, int previous) {
    if (current == previous) return null;
    if (previous <= 0 && current >= minChange) return ChangeKind.added;
    if (current <= 0 && previous >= minChange) return ChangeKind.gone;
    if (previous <= 0 || current <= 0) return null;
    final change = BigInt.from(current) - BigInt.from(previous);
    if (change.abs() < BigInt.from(minChange)) return null;
    if (change.abs() * BigInt.from(100) < BigInt.from(previous) * BigInt.from(minPercent)) return null;
    return change.isNegative ? ChangeKind.down : ChangeKind.up;
  }

  /// Whole percentage, rounded half away from zero.
  static int _percent(int change, int previous) {
    final scaled = BigInt.from(change) * BigInt.from(200) ~/ BigInt.from(previous);
    final rounded = scaled.isNegative ? (scaled - BigInt.one) ~/ BigInt.two : (scaled + BigInt.one) ~/ BigInt.two;
    return rounded.toInt();
  }

  static int _absCompare(int a, int b) => BigInt.from(a).abs().compareTo(BigInt.from(b).abs());

  static ({String label, int count, int amount})? _mostly(List<ReviewLine> now, List<ReviewLine> before, int change) {
    if (change == 0) return null;
    final current = <String, ({String label, int count, int amount})>{};
    for (final l in now) {
      final key = MerchantKey.of(l.label);
      final old = current[key];
      current[key] = (
        label: old?.label ?? MerchantKey.display(l.label),
        count: (old?.count ?? 0) + 1,
        amount: (old?.amount ?? 0) + l.expense,
      );
    }
    final previous = <String, int>{};
    for (final l in before) {
      final key = MerchantKey.of(l.label);
      previous[key] = (previous[key] ?? 0) + l.expense;
    }
    ({String label, int count, int amount})? best;
    BigInt? bestDelta;
    final keys = {...current.keys, ...previous.keys}.toList()..sort();
    for (final key in keys) {
      final delta = BigInt.from(current[key]?.amount ?? 0) - BigInt.from(previous[key] ?? 0);
      // Same direction as the category's change, and the largest such move.
      if (delta.sign != BigInt.from(change).sign) continue;
      if (bestDelta == null || delta.abs() > bestDelta.abs()) {
        bestDelta = delta;
        best = current[key] ?? (label: MerchantKey.display(key), count: 0, amount: 0);
      }
    }
    if (best == null || bestDelta == null) return null;
    if (bestDelta.abs() * BigInt.from(payeeShareDivisor) < BigInt.from(change).abs()) return null;
    return best;
  }

  /// The sentence for one item. [amount] formats (and hides, in privacy mode) every amount.
  static String sentence(ChangeLine c, String Function(int minor) amount, String previousMonthName) {
    final mostly = c.payee == null ? '' : ', mostly ${c.payee} (${_entries(c.payeeCount)}, ${amount(c.payeeAmount)})';
    switch (c.kind) {
      case ChangeKind.up:
        return '${c.label} up ${amount(c.change)} (+${c.percent}%) vs $previousMonthName$mostly.';
      case ChangeKind.down:
        return '${c.label} down ${amount(-c.change)} (−${-(c.percent ?? 0)}%) vs $previousMonthName$mostly.';
      case ChangeKind.added:
        final single = c.lines.length == 1 ? ' 1 entry: ${MerchantKey.display(c.lines.single.label)}.' : '';
        return '${c.label} ${amount(c.current)}, new this month.$single';
      case ChangeKind.gone:
        return '${c.label}: nothing this month, ${amount(c.previous)} in $previousMonthName.';
    }
  }

  static String _entries(int n) => n == 1 ? '1 entry' : '$n entries';
}
