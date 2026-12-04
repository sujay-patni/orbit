/// Investments rework (0.6, owner-approved PLAN R.3 D): money on a platform's Stocks or Mutual funds account
/// that no recorded holding explains. Derived, never stored: `balance − open cost of the holdings on it`.
/// Entries made from the Transactions page move only the balance, so they land here; trades, SIPs and IPOs
/// move the balance and the open cost together.
library;

import 'package:orbit/features/investments/domain/holdings.dart';
import 'package:orbit/features/investments/domain/investment_ledger.dart';
import 'package:orbit/features/investments/domain/investment_model.dart';

/// One platform × type account: Stocks or Mutual funds.
class TypeAccount {
  const TypeAccount({
    required this.platform,
    required this.kind,
    required this.accountId,
    required this.balancePaise,
    required this.investedPaise,
    required this.unaccountedPaise,
  });
  final Platform platform;

  /// [AssetKind.stock] or [AssetKind.mf].
  final AssetKind kind;
  final String accountId;
  final int balancePaise;

  /// Open cost of the holdings recorded on this account.
  final int investedPaise;

  /// Null when a holding on the account needs attention (its cost is unknown, so the difference is too).
  final int? unaccountedPaise;

  String get typeLabel => kind == AssetKind.mf ? 'Mutual funds' : 'Stocks';
}

abstract final class Unaccounted {
  /// The type accounts of every platform, in platform order, Stocks before Mutual funds. [balances] are
  /// today's ledger balances; [holdings] defaults to every holding.
  static List<TypeAccount> of(InvestmentSnapshot s, Map<String, int> balances, {List<Holding>? holdings}) {
    final all = holdings ?? Holdings.of(s);
    final byAccount = <String, List<Holding>>{};
    for (final h in all) {
      final account = InvestmentLedger.investmentAccountId(s, h.instrument);
      if (account != null) byAccount.putIfAbsent(account, () => []).add(h);
    }
    final seen = <String>{};
    return [
      for (final p in s.platforms)
        for (final (kind, account) in [(AssetKind.stock, p.stocksAccountId), (AssetKind.mf, p.mfAccountId)])
          if (account != null && seen.add(account))
            _row(p, kind, account, balances[account] ?? 0, byAccount[account] ?? const []),
    ];
  }

  static TypeAccount _row(Platform p, AssetKind kind, String account, int balance, List<Holding> held) {
    final invested = Holdings.totalCost(held.where((h) => h.problem == null).toList());
    return TypeAccount(
      platform: p,
      kind: kind,
      accountId: account,
      balancePaise: balance,
      investedPaise: invested,
      unaccountedPaise: held.any((h) => h.problem != null) ? null : balance - invested,
    );
  }

  /// The sum of every known Unaccounted amount (positive and negative).
  static int total(List<TypeAccount> rows) => rows.fold(0, (sum, r) => sum + (r.unaccountedPaise ?? 0));
}
