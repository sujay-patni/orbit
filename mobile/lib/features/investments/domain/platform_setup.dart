/// Investments rework (0.6, owner-approved PLAN R.3 A–B, R.11, R.13): a platform creates its own accounts,
/// one per type ("Groww · Stocks", "Groww · Mutual funds", and "Groww · IPO" when IPOs are ticked), in the
/// Investments account group. The only account chosen at setup is the platform's default funding bank.
library;

import 'package:orbit/features/investments/domain/investment_ledger.dart';
import 'package:orbit/features/investments/domain/investment_model.dart';
import 'package:orbit/shared/ledger/domain/models.dart';

/// What the platform form asks for.
class PlatformSetupDraft {
  const PlatformSetupDraft({
    this.id,
    required this.name,
    required this.stocks,
    required this.funds,
    this.ipos = false,
    required this.fundingAccountId,
    this.mfFundingAccountId,
    this.chargesCategoryId,
    this.gainCategoryId,
    this.lossCategoryId,
  });

  /// Null for a new platform.
  final String? id;
  final String name;
  final bool stocks, funds, ipos;

  /// The platform's default account for trades ("each platform should have a default account").
  final String? fundingAccountId;

  /// Optional override for mutual funds ("Funds use a different bank").
  final String? mfFundingAccountId;
  final String? chargesCategoryId, gainCategoryId, lossCategoryId;
}

/// The writes one platform save needs; applied in one transaction by the repository.
class PlatformSetupPlan {
  const PlatformSetupPlan(this.platform, {this.newGroup, this.newAccounts = const [], this.renamed = const []});
  final Platform platform;
  final AccountGroup? newGroup;
  final List<Account> newAccounts;
  final List<Account> renamed;
}

abstract final class PlatformSetup {
  static const groupName = 'Investments';

  static String accountName(String platform, String type) => '$platform · $type';

  /// The account group new type accounts go to: the one named Investments, else the first investment-kind
  /// group, else a new "Investments" group (returned as `$2`).
  static (String, AccountGroup?) investmentsGroup(OrbitData d, String Function() newId) {
    final kinds = d.groups.where((g) => g.kind == GroupKind.investment).toList()
      ..sort((a, b) => a.sortOrder.compareTo(b.sortOrder));
    final named = kinds.where((g) => g.name.trim().toLowerCase() == groupName.toLowerCase()).firstOrNull;
    final found = named ?? kinds.firstOrNull;
    if (found != null) return (found.id, null);
    final order = d.groups.fold(-1, (m, g) => g.sortOrder > m ? g.sortOrder : m) + 1;
    final g = AccountGroup(id: newId(), name: groupName, kind: GroupKind.investment, sortOrder: order);
    return (g.id, g);
  }

  /// Plans [draft]; `$2` says why it can't be saved.
  static (PlatformSetupPlan?, String?) plan(
    InvestmentSnapshot s,
    OrbitData d,
    PlatformSetupDraft draft,
    String Function() newId,
  ) {
    final name = draft.name.trim();
    if (name.isEmpty) return (null, 'Enter a name');
    if (!draft.stocks && !draft.funds) return (null, 'Choose stocks or mutual funds');
    if (draft.fundingAccountId == null) return (null, 'Choose the default account for trades');
    final old = draft.id == null ? null : s.platforms.where((p) => p.id == draft.id).firstOrNull;
    if (draft.id != null && old == null) return (null, 'This platform no longer exists');
    final instruments = old == null ? const <Instrument>[] : s.instruments.where((i) => i.platformId == old.id);
    if (!draft.stocks && instruments.any((i) => i.kind == AssetKind.stock)) {
      return (null, 'Stocks are held here. Remove those holdings before unticking Stocks.');
    }
    if (!draft.funds && instruments.any((i) => i.kind == AssetKind.mf)) {
      return (null, 'Mutual funds are held here. Remove those holdings before unticking Mutual funds.');
    }
    if (!draft.ipos && old?.ipoAccountId != null && s.ipos.any((a) => instruments.any((i) => i.id == a.instrumentId))) {
      return (null, 'IPOs are recorded here. Keep IPOs ticked.');
    }

    final accounts = {for (final a in d.accounts) a.id: a};
    final (groupId, newGroup) = investmentsGroup(d, newId);
    var order = d.accounts.where((a) => a.groupId == groupId).fold(-1, (m, a) => a.sortOrder > m ? a.sortOrder : m);
    final created = <Account>[];
    String? ensure(bool wanted, String? current, String type) {
      if (!wanted) return null;
      if (current != null) return current;
      final a = Account(
        id: newId(),
        name: accountName(name, type),
        groupId: groupId,
        currency: InvestmentLedger.currency,
        hidden: false,
        sortOrder: ++order,
      );
      created.add(a);
      return a.id;
    }

    final stocks = ensure(draft.stocks, old?.stocksAccountId, 'Stocks');
    final mf = ensure(draft.funds, old?.mfAccountId, 'Mutual funds');
    final ipo = ensure(draft.ipos, old?.ipoAccountId, 'IPO');
    final renamed = <Account>[];
    if (old != null && old.name != name) {
      for (final (id, type) in [(stocks, 'Stocks'), (mf, 'Mutual funds'), (ipo, 'IPO')]) {
        final a = accounts[id];
        if (a != null && a.name == accountName(old.name, type)) renamed.add(a.copyWith(name: accountName(name, type)));
      }
    }
    final platform = Platform(
      id: old?.id ?? newId(),
      name: name,
      fundingAccountId: draft.fundingAccountId,
      stocksAccountId: stocks,
      mfAccountId: mf,
      ipoAccountId: ipo,
      otherAccountId: old?.otherAccountId,
      mfFundingAccountId: mf == null ? null : draft.mfFundingAccountId,
      chargesCategoryId: draft.chargesCategoryId,
      gainCategoryId: draft.gainCategoryId,
      lossCategoryId: draft.lossCategoryId,
    );
    return (
      PlatformSetupPlan(
        platform,
        newGroup: created.isEmpty ? null : newGroup,
        newAccounts: created,
        renamed: renamed,
      ),
      null,
    );
  }
}
