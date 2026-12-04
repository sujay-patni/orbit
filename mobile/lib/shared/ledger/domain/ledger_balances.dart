import 'package:orbit/core/utils/dates.dart';
import 'package:orbit/shared/ledger/domain/amount_calculator.dart';
import 'package:orbit/shared/ledger/domain/models.dart';

/// Ledger balances through a date. All cutoffs are exclusive
/// instants; dates include the entire local day. Sums are exact (BigInt) before narrowing, so a valid
/// final balance never depends on row order.
int balanceBefore(Iterable<Tx> txs, String accountId, int endExclusiveEpoch) =>
    _reduceBalances(txs, endExclusiveEpoch, accountId)[accountId] ?? 0;

Map<String, int> balancesThrough(Iterable<Tx> txs, LocalDate date) =>
    _reduceBalances(txs, date.plusDays(1).startOfDayEpochMs);

/// Every account's balance from entries before an exact instant.
Map<String, int> balancesBeforeEpoch(Iterable<Tx> txs, int endExclusiveEpoch) =>
    _reduceBalances(txs, endExclusiveEpoch);

class BalanceRangeError implements Exception {
  BalanceRangeError(this.message);
  final String message;
}

final _maxLong = BigInt.parse('9223372036854775807');
final _minLong = BigInt.parse('-9223372036854775808');

int _checkedLong(BigInt v) {
  if (v > _maxLong || v < _minLong) throw BalanceRangeError('Balance exceeds supported range');
  return v.toInt();
}

Map<String, int> _reduceBalances(Iterable<Tx> txs, int cutoff, [String? onlyAccount]) {
  final sums = <String, BigInt>{};
  void add(String id, BigInt amount) {
    if (onlyAccount == null || onlyAccount == id) sums[id] = (sums[id] ?? BigInt.zero) + amount;
  }

  for (final t in txs) {
    if (t.date >= cutoff) continue;
    final amount = BigInt.from(t.amount);
    switch (t.type) {
      case TxType.income:
        add(t.accountId, amount);
      case TxType.expense:
        add(t.accountId, -amount);
      case TxType.transfer:
        add(t.accountId, -amount);
        if (t.toAccountId != null) add(t.toAccountId!, BigInt.from(t.toAmount ?? t.amount));
      default:
        throw ArgumentError('Unknown transaction type');
    }
  }
  return sums.map((k, v) => MapEntry(k, _checkedLong(v)));
}

enum LedgerReadiness { loading, catchingUp, ready }

/// Current-ledger view through a date, not an immutable historical database or FX snapshot.
class BalanceSnapshot {
  const BalanceSnapshot(this.asOfDate, this.currencyByAccount, this.balancesByAccount);
  final LocalDate asOfDate;
  final Map<String, String> currencyByAccount;
  final Map<String, int> balancesByAccount;
}

sealed class BalanceSnapshotResult {
  const BalanceSnapshotResult();
}

class SnapshotPending extends BalanceSnapshotResult {
  const SnapshotPending(this.readiness);
  final LedgerReadiness readiness;
}

class SnapshotReady extends BalanceSnapshotResult {
  const SnapshotReady(this.snapshot);
  final BalanceSnapshot snapshot;
}

class SnapshotInvalid extends BalanceSnapshotResult {
  const SnapshotInvalid(this.reason, [this.accountIds = const {}]);
  final String reason;
  final Set<String> accountIds;
}

/// Caller supplies coherent loaded rows and readiness; this function never posts recurring entries.
BalanceSnapshotResult balanceSnapshot(
  Iterable<Tx> txs,
  List<Account> accounts,
  LocalDate date,
  LedgerReadiness readiness,
) {
  if (readiness != LedgerReadiness.ready) return SnapshotPending(readiness);
  final byId = {for (final a in accounts) a.id: a};
  if (byId.length != accounts.length) return const SnapshotInvalid('Duplicate account IDs');
  final cutoff = date.plusDays(1).startOfDayEpochMs;
  final rows = txs.where((t) => t.date < cutoff).toList();
  final missing = <String>{};
  for (final t in rows) {
    if (!byId.containsKey(t.accountId)) missing.add(t.accountId);
    if (t.type == TxType.transfer) {
      final to = t.toAccountId;
      if (to == null) return SnapshotInvalid('Transfer has no destination', {t.accountId});
      if (!byId.containsKey(to)) missing.add(to);
      if (byId.containsKey(to) &&
          byId.containsKey(t.accountId) &&
          byId[to]?.currency != byId[t.accountId]?.currency &&
          t.toAmount == null) {
        return SnapshotInvalid('Foreign transfer has no destination amount', {t.accountId, to});
      }
    }
  }
  if (missing.isNotEmpty) return SnapshotInvalid('Missing account references', missing);
  final emptyCurrencies = {
    for (final a in accounts)
      if (a.currency.trim().isEmpty) a.id,
  };
  if (emptyCurrencies.isNotEmpty) return SnapshotInvalid('Missing account currency', emptyCurrencies);
  try {
    final values = _reduceBalances(rows, cutoff);
    return SnapshotReady(
      BalanceSnapshot(
        date,
        {for (final a in accounts) a.id: a.currency},
        {for (final a in accounts) a.id: values[a.id] ?? 0},
      ),
    );
  } on BalanceRangeError {
    return const SnapshotInvalid('Balance exceeds supported range');
  } on ArgumentError {
    return const SnapshotInvalid('Unknown transaction type');
  }
}

sealed class MoneyConversion {
  const MoneyConversion();
}

class ConversionComplete extends MoneyConversion {
  const ConversionComplete(this.minor);
  final int minor;
}

class ConversionIncomplete extends MoneyConversion {
  const ConversionIncomplete(this.currencyCodes);
  final Set<String> currencyCodes;
}

class ConversionInvalid extends MoneyConversion {
  const ConversionInvalid(this.reason, [this.currencyCodes = const {}]);
  final String reason;
  final Set<String> currencyCodes;
}

/// Strict current saved rates; same-currency amounts need no exchange rate.
MoneyConversion convertAtSavedRates(int minor, String from, String to, List<Currency> currencies) {
  if (from.trim().isEmpty || to.trim().isEmpty) return const ConversionInvalid('Missing currency code');
  if (from == to) return ConversionComplete(minor);
  if (currencies.where((c) => c.main).length != 1) return const ConversionInvalid('Expected one main currency');
  if (currencies.map((c) => c.code).toSet().length != currencies.length) {
    return const ConversionInvalid('Duplicate currency codes');
  }
  final rates = {for (final c in currencies) c.code: c.main ? 1.0 : c.rate};
  final missing = {
    for (final c in [from, to])
      if (!rates.containsKey(c)) c,
  };
  if (missing.isNotEmpty) return ConversionIncomplete(missing);
  final invalid = {
    for (final c in [from, to])
      if (!rates[c]!.isFinite || rates[c]! <= 0) c,
  };
  if (invalid.isNotEmpty) return ConversionInvalid('Invalid exchange rate', invalid);
  try {
    return ConversionComplete(convertMinor(minor, rates[from]!, rates[to]!));
  } catch (_) {
    return ConversionInvalid('Converted amount exceeds supported range', {from, to});
  }
}

sealed class ValuationResult {
  const ValuationResult();
}

class ValuationComplete extends ValuationResult {
  const ValuationComplete(this.currency, this.assets, this.liabilities);
  final String currency;
  final int assets, liabilities;

  /// Math.addExact: throws on overflow.
  int get net {
    final r = BigInt.from(assets) + BigInt.from(liabilities);
    return _checkedLong(r);
  }
}

class ValuationIncomplete extends ValuationResult {
  const ValuationIncomplete(this.currencyCodes, this.accountIds);
  final Set<String> currencyCodes, accountIds;
}

class ValuationInvalid extends ValuationResult {
  const ValuationInvalid(this.reason, {this.currencyCodes = const {}, this.accountIds = const {}});
  final String reason;
  final Set<String> currencyCodes, accountIds;
}

/// Current inclusion flags/rates apply even for past dates. Never presents a partial sum as a total.
ValuationResult aggregateBalances(BalanceSnapshot snapshot, List<Account> accounts, List<Currency> currencies) {
  final mains = currencies.where((c) => c.main).toList();
  if (mains.length != 1) return const ValuationInvalid('Expected one main currency');
  final main = mains.single.code;
  if (accounts.map((a) => a.id).toSet().length != accounts.length) {
    return const ValuationInvalid('Duplicate account IDs');
  }
  if (currencies.map((c) => c.code).toSet().length != currencies.length) {
    return const ValuationInvalid('Duplicate currency codes');
  }
  final included = accounts.where((a) => a.includeInTotals && !a.deleted).toList();
  final inconsistent = {
    for (final a in included)
      if (!snapshot.balancesByAccount.containsKey(a.id) || snapshot.currencyByAccount[a.id] != a.currency) a.id,
  };
  if (inconsistent.isNotEmpty) return ValuationInvalid('Account snapshot mismatch', accountIds: inconsistent);
  var assets = BigInt.zero, liabilities = BigInt.zero;
  final missingCodes = <String>{}, missingAccounts = <String>{};
  for (final a in included) {
    switch (convertAtSavedRates(snapshot.balancesByAccount[a.id]!, a.currency, main, currencies)) {
      case ConversionComplete(:final minor):
        if (minor >= 0) {
          assets += BigInt.from(minor);
        } else {
          liabilities += BigInt.from(minor);
        }
      case ConversionIncomplete(:final currencyCodes):
        missingCodes.addAll(currencyCodes);
        missingAccounts.add(a.id);
      case ConversionInvalid(:final reason, :final currencyCodes):
        return ValuationInvalid(reason, currencyCodes: currencyCodes, accountIds: {a.id});
    }
  }
  if (missingCodes.isNotEmpty) return ValuationIncomplete(missingCodes, missingAccounts);
  try {
    return ValuationComplete(main, _checkedLong(assets), _checkedLong(liabilities));
  } on BalanceRangeError {
    return const ValuationInvalid('Aggregate exceeds supported range');
  }
}
