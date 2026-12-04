import 'dart:collection';

import 'package:orbit/core/utils/dates.dart';
import 'package:orbit/core/utils/parsing.dart';
import 'package:orbit/shared/ledger/domain/models.dart';

/// Per-month budgets: period 0 is the original amount and
/// the other rows are YYYYMM. A month's budget is the row with the greatest period <= that month.
int periodKey(YearMonth ym) => ym.key;

extension BudgetPeriods on Budget {
  /// Every row, period 0 included, in period order.
  SplayTreeMap<int, int> periodRows() {
    final rows = SplayTreeMap<int, int>()..[0] = amount;
    for (final part in periods.split(',')) {
      final kv = part.split(':');
      if (kv.length != 2) continue;
      final key = parseInt32OrNull(kv[0].trim());
      final value = parseIntOrNull(kv[1].trim());
      if (key != null && key > 0 && value != null) rows[key] = value;
    }
    return rows;
  }

  int amountFor(YearMonth ym) {
    final rows = periodRows();
    return rows[rows.lastKeyBefore(periodKey(ym) + 1)!]!;
  }

  /// What the default budget row shows: the amount in force from the last row on.
  int get defaultAmount {
    final rows = periodRows();
    return rows[rows.lastKey()]!;
  }

  Budget _withRows(Map<int, int> rows) {
    final later = SplayTreeMap<int, int>.from(Map.fromEntries(rows.entries.where((e) => e.key > 0)));
    return copyWith(amount: rows[0] ?? amount, periods: later.entries.map((e) => '${e.key}:${e.value}').join(','));
  }

  /// Editing one month writes that month and, unless the next month already has its own row, writes
  /// the next month back to the amount in force before, so only the edited month changes.
  Budget withMonthAmount(YearMonth ym, int value) {
    final rows = periodRows();
    final next = periodKey(ym.plusMonths(1));
    if (!rows.containsKey(next)) rows[next] = amountFor(ym.plusMonths(1));
    rows[periodKey(ym)] = value;
    return _withRows(rows);
  }

  /// A changed default applies from next month, and later rows that still held the old default
  /// follow it; months set on their own keep their amount.
  Budget withDefaultAmount(int value, YearMonth thisMonth) {
    final rows = periodRows();
    final old = defaultAmount;
    final next = periodKey(thisMonth.plusMonths(1));
    rows[next] = value;
    for (final k in rows.keys.where((k) => k > next && rows[k] == old).toList()) {
      rows[k] = value;
    }
    return _withRows(rows);
  }
}
