/// Investments rework (0.6, owner-approved PLAN R.4 and R.13): the one-time update of existing platforms to
/// platform × type accounts. Detection uses the platforms' saved account links only, never account names.
///
/// - A platform's stocks account becomes "`<Platform>` · Stocks", its mutual funds account
///   "`<Platform>` · Mutual funds"; both move to the Investments group when they sit elsewhere.
/// - The "other holdings" account (e.g. PF Fund) is unlinked and becomes a plain Investments account. Its
///   OTHER holdings are detached (owner: "Detach"): their records go, every ledger entry stays as recorded.
/// - A platform left with no account and no holding is removed.
///
/// No ledger entry is written, changed or deleted. Running it again on the result finds nothing to do.
library;

import 'package:orbit/features/investments/domain/investment_ledger.dart';
import 'package:orbit/features/investments/domain/investment_model.dart';
import 'package:orbit/features/investments/domain/platform_setup.dart';
import 'package:orbit/shared/ledger/domain/models.dart';

/// One line of the preview.
class MigrationChange {
  const MigrationChange(this.from, this.to);
  final String from, to;
}

class AccountMigrationPlan {
  const AccountMigrationPlan({
    required this.snapshot,
    this.accounts = const [],
    this.newGroup,
    this.renames = const [],
    this.unlinked = const [],
    this.removedPlatforms = const [],
    this.detachedEntries = 0,
    this.warnings = const [],
  });

  /// The investment records after the update.
  final InvestmentSnapshot snapshot;

  /// Accounts whose name or group changes.
  final List<Account> accounts;
  final AccountGroup? newGroup;
  final List<MigrationChange> renames;

  /// Accounts that stop belonging to a platform (they stay as plain Investments accounts).
  final List<String> unlinked;
  final List<String> removedPlatforms;

  /// Ledger entries of detached OTHER holdings; they stay exactly as recorded.
  final int detachedEntries;

  /// Shapes the update leaves alone, said plainly for the owner to review.
  final List<String> warnings;

  bool get hasChanges => accounts.isNotEmpty || unlinked.isNotEmpty || removedPlatforms.isNotEmpty;
}

abstract final class AccountMigration {
  /// The update for [s] and [d]; `$2` says why it can't be applied (the records would not validate).
  static (AccountMigrationPlan?, String?) plan(
    InvestmentSnapshot s,
    OrbitData d,
    String Function() newId, {
    bool validate = true,
  }) {
    final accounts = {for (final a in d.accounts) a.id: a};
    final groups = {for (final g in d.groups) g.id: g};
    final (groupId, newGroup) = PlatformSetup.investmentsGroup(d, newId);
    final changed = <String, Account>{};
    final renames = <MigrationChange>[];
    final warnings = <String>{};
    var groupUsed = false;

    final linkCount = <String, int>{};
    for (final p in s.platforms) {
      for (final id in {?p.stocksAccountId, ?p.mfAccountId}) {
        linkCount[id] = (linkCount[id] ?? 0) + 1;
      }
    }

    Account? usable(String id, String role) {
      final a = accounts[id];
      if (a == null || a.deleted) {
        warnings.add('$role: the linked account no longer exists. Edit the platform to fix it.');
        return null;
      }
      if (a.hidden) warnings.add('${a.name} is archived. It is updated but stays archived.');
      if (a.currency != InvestmentLedger.currency) {
        warnings.add('${a.name} is not in ${InvestmentLedger.currency}, so it is left as it is.');
        return null;
      }
      return a;
    }

    void regroup(Account a) {
      final current = changed[a.id] ?? a;
      if (groups[current.groupId]?.kind == GroupKind.investment) return;
      changed[a.id] = current.copyWith(groupId: groupId);
      groupUsed = true;
    }

    for (final p in s.platforms) {
      for (final (id, type) in [(p.stocksAccountId, 'Stocks'), (p.mfAccountId, 'Mutual funds')]) {
        if (id == null) continue;
        if ((linkCount[id] ?? 0) > 1) {
          warnings.add(
            '${accounts[id]?.name ?? 'An account'} is used by more than one platform, so it is not renamed.',
          );
          continue;
        }
        final a = usable(id, '${p.name} $type');
        if (a == null) continue;
        final target = PlatformSetup.accountName(p.name, type);
        if (a.name != target) {
          changed[a.id] = (changed[a.id] ?? a).copyWith(name: target);
          renames.add(MigrationChange(a.name, target));
        }
        regroup(a);
      }
    }

    // OTHER holdings and their account: detached and unlinked.
    final unlinked = <String>[];
    final detachedInstruments = <String>{};
    for (final p in s.platforms) {
      final id = p.otherAccountId;
      if (id == null) continue;
      final a = accounts[id];
      if (a != null && !a.deleted) {
        unlinked.add(a.name);
        regroup(a);
      }
      detachedInstruments.addAll(
        s.instruments.where((i) => i.platformId == p.id && i.kind == AssetKind.other).map((i) => i.id),
      );
    }
    final detachedTrades = {
      for (final t in s.trades)
        if (detachedInstruments.contains(t.instrumentId)) t.id,
    };
    final detachedEntries = {
      for (final t in s.trades)
        if (detachedTrades.contains(t.id))
          for (final l in t.legs) l.txId,
    }.length;
    var platforms = [for (final p in s.platforms) p.otherAccountId == null ? p : p.copyWith(otherAccountId: null)];
    final instruments = s.instruments.where((i) => !detachedInstruments.contains(i.id)).toList();
    final removed = [
      for (final p in platforms)
        if (p.stocksAccountId == null &&
            p.mfAccountId == null &&
            p.ipoAccountId == null &&
            !instruments.any((i) => i.platformId == p.id))
          p,
    ];
    platforms = platforms.where((p) => !removed.contains(p)).toList();
    final conversions = [
      for (final c in s.conversions)
        if (c.tradeIds.any((id) => !detachedTrades.contains(id)))
          ConversionBatch(
            id: c.id,
            at: c.at,
            platformId: c.platformId,
            tradeIds: c.tradeIds.where((id) => !detachedTrades.contains(id)).toList(),
            instrumentIds: c.instrumentIds.where((id) => !detachedInstruments.contains(id)).toList(),
          ),
    ];
    final next = s.copyWith(
      platforms: platforms,
      instruments: instruments,
      trades: s.trades.where((t) => !detachedTrades.contains(t.id)).toList(),
      conversions: conversions,
    );
    final plan = AccountMigrationPlan(
      snapshot: next,
      accounts: changed.values.toList(),
      newGroup: groupUsed ? newGroup : null,
      renames: renames,
      unlinked: unlinked,
      removedPlatforms: [for (final p in removed) p.name],
      detachedEntries: detachedEntries,
      warnings: warnings.toList(),
    );
    final ledgerNext = d.copyWith(
      groups: [...d.groups, ?plan.newGroup],
      accounts: [for (final a in d.accounts) changed[a.id] ?? a],
    );
    if (!validate) return (plan, null);
    final issues = InvestmentLedger.validate(next, ledgerNext);
    if (issues.isNotEmpty) return (null, issues.first);
    return (plan, null);
  }

  /// Whether the update has anything to do, from the accounts and groups alone (cheap; for the banner).
  static bool needed(InvestmentSnapshot s, List<AccountGroup> groups, List<Account> accounts) {
    if (s.platforms.isEmpty) return false;
    final d = OrbitData(
      groups: groups,
      accounts: accounts,
      categories: const [],
      txs: const [],
      recurring: const [],
      currencies: const [],
    );
    var n = 0;
    return plan(s, d, () => 'check-${n++}', validate: false).$1?.hasChanges ?? false;
  }
}
