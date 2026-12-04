import 'package:flutter/foundation.dart';
import 'package:orbit/core/modules/module_state.dart';
import 'package:orbit/core/utils/india_market.dart';
import 'package:orbit/shared/ledger/domain/ledger_view.dart';
import 'package:orbit/shared/ledger/domain/models.dart';

// The one table of "what a feature needs first" (F8 PLAN §3, R1 ruling 25 Nov). Every form reads it;
// no form checks emptiness itself. Pure: a function of the ledger, module state and the facts that only
// a feature can know (platforms, holdings, people), which the caller passes in [PrereqFacts].
//
// Lives in `shared/` rather than `core/` because it reads [LedgerView]; core may import only core.

/// Account kinds that can fund things: what "a bank account" means in the rules.
const fundingKinds = {GroupKind.bank, GroupKind.savings, GroupKind.debit};

/// What a feature needs.
@immutable
sealed class Need {
  const Need();

  /// [count] accounts that are live and shown, optionally of one of [kinds] and in [currency].
  const factory Need.account({Set<String>? kinds, String? currency, int count}) = AccountNeed;

  /// A pickable category of [type] (`expense` or `income`).
  const factory Need.category(String type) = CategoryNeed;

  /// An investment platform set up for [assetKind] (F5 owns the kinds, `AssetKind.name`: `stock`, `mf`, `other`).
  const factory Need.platform(String assetKind) = PlatformNeed;

  /// A holding with units to sell.
  const factory Need.holding() = HoldingNeed;

  /// A person or group to share with.
  const factory Need.person() = PersonNeed;

  /// An optional module that must be on.
  const factory Need.module(OrbitModule module) = ModuleNeed;
}

class AccountNeed extends Need {
  const AccountNeed({this.kinds, this.currency, this.count = 1});
  final Set<String>? kinds;
  final String? currency;
  final int count;

  /// The accounts that meet this need, in [ledger] order.
  Iterable<Account> matching(LedgerView ledger) => ledger.liveAccounts.where(
    (a) =>
        !a.hidden &&
        (kinds == null || kinds!.contains(ledger.kindOf(a.id))) &&
        (currency == null || a.currency == currency),
  );

  @override
  bool operator ==(Object other) =>
      other is AccountNeed && setEquals(other.kinds, kinds) && other.currency == currency && other.count == count;
  @override
  int get hashCode => Object.hash(kinds == null ? null : Object.hashAllUnordered(kinds!), currency, count);
}

class CategoryNeed extends Need {
  const CategoryNeed(this.type);
  final String type;
  @override
  bool operator ==(Object other) => other is CategoryNeed && other.type == type;
  @override
  int get hashCode => type.hashCode;
}

class PlatformNeed extends Need {
  const PlatformNeed(this.assetKind);
  final String assetKind;
  @override
  bool operator ==(Object other) => other is PlatformNeed && other.assetKind == assetKind;
  @override
  int get hashCode => assetKind.hashCode;
}

class HoldingNeed extends Need {
  const HoldingNeed();
  @override
  bool operator ==(Object other) => other is HoldingNeed;
  @override
  int get hashCode => 0;
}

class PersonNeed extends Need {
  const PersonNeed();
  @override
  bool operator ==(Object other) => other is PersonNeed;
  @override
  int get hashCode => 1;
}

class ModuleNeed extends Need {
  const ModuleNeed(this.module);
  final OrbitModule module;
  @override
  bool operator ==(Object other) => other is ModuleNeed && other.module == module;
  @override
  int get hashCode => module.hashCode;
}

/// One missing prerequisite as the person sees it: what is missing and how to create it.
@immutable
class Prereq {
  const Prereq({
    required this.need,
    required this.missingText,
    required this.createLabel,
    required this.createRoute,
    this.helpId,
  });
  final Need need;

  /// One sentence: "You need an account first."
  final String missingText;

  /// The button: "Add account".
  final String createLabel;

  /// Where Create goes. Creators pop with the new id (`Navigator.push<String>`) so the caller selects it.
  final String createRoute;

  /// The Help article that explains this need.
  final String? helpId;
}

/// What the ledger cannot say. Features fill in what they know; the defaults mean "none yet".
@immutable
class PrereqFacts {
  const PrereqFacts({
    required this.ledger,
    this.modules = const ModuleState(),
    this.platformAssetKinds = const {},
    this.hasHolding = false,
    this.hasPerson = false,
  });
  final LedgerView ledger;
  final ModuleState modules;

  /// Asset kinds that have a platform set up (F5).
  final Set<String> platformAssetKinds;
  final bool hasHolding, hasPerson;

  bool meets(Need need) => switch (need) {
    AccountNeed() => need.matching(ledger).length >= need.count,
    CategoryNeed(:final type) => ledger.pickableCategories(type).isNotEmpty,
    PlatformNeed(:final assetKind) => platformAssetKinds.contains(assetKind),
    HoldingNeed() => hasHolding,
    PersonNeed() => hasPerson,
    ModuleNeed(:final module) => modules.isOn(module),
  };
}

/// Features with prerequisites (PLAN §3.2). Flow tickets add or extend rows here: a one-line change with
/// its test.
enum OrbitFeature {
  addExpense,
  addIncome,
  transfer,
  cardBill,
  budget,
  goal,
  recurring,
  investmentSetup,
  investmentBuy,
  investmentSell,
  sipIpo,
  realTrading,
  splitBill,
  captureReview,
  agents,
}

abstract final class PrereqRules {
  static String accountRoute({String? kind, String? currency}) {
    final query = [if (kind != null) 'kind=$kind', if (currency != null) 'currency=$currency'];
    return query.isEmpty ? 'accountEdit/new' : 'accountEdit/new?${query.join('&')}';
  }

  static String moduleRoute(OrbitModule m) => 'settings/features?module=${m.id}';

  static Prereq _account() => Prereq(
    need: const Need.account(),
    missingText: 'You need an account first.',
    createLabel: 'Add account',
    createRoute: accountRoute(),
    helpId: 'accounts-add',
  );

  static Prereq _category(String type) => Prereq(
    need: Need.category(type),
    missingText: 'You need ${type == TxType.income ? 'an income' : 'an expense'} category first.',
    createLabel: 'Add category',
    createRoute: 'categories/$type',
    helpId: 'categories',
  );

  static Prereq _module(OrbitModule m) => Prereq(
    need: Need.module(m),
    missingText: '${m.label} is turned off.',
    createLabel: 'Turn on ${m.label}',
    createRoute: moduleRoute(m),
    helpId: 'features',
  );

  static Prereq _inrAccount({required String kind, required String what}) => Prereq(
    need: Need.account(kinds: {kind}, currency: IndiaMarket.currency),
    missingText: 'Investments follow Indian market rules. Add an ${IndiaMarket.currency} $what first.',
    createLabel: 'Add account',
    createRoute: accountRoute(kind: kind, currency: IndiaMarket.currency),
    helpId: 'investments-setup',
  );

  static Prereq _platform(String assetKind) => Prereq(
    need: Need.platform(assetKind),
    missingText: 'Set up the app or broker you invest through first.',
    createLabel: 'Set up platform',
    createRoute: 'investments/setup',
    helpId: 'investments-setup',
  );

  /// What [feature] needs, in the order the person should create it.
  static List<Prereq> of(OrbitFeature feature, {String assetKind = 'stock'}) => switch (feature) {
    OrbitFeature.addExpense => [_account(), _category(TxType.expense)],
    OrbitFeature.addIncome => [_account(), _category(TxType.income)],
    OrbitFeature.recurring => [_account(), _category(TxType.expense)],
    OrbitFeature.transfer => [
      Prereq(
        need: const Need.account(count: 2),
        missingText: 'Transfers move money between two accounts. Add a second account.',
        createLabel: 'Add account',
        createRoute: accountRoute(),
        helpId: 'getting-started-transfer',
      ),
    ],
    OrbitFeature.cardBill => [
      Prereq(
        need: const Need.account(kinds: {GroupKind.card}),
        missingText: 'Add a credit card account first.',
        createLabel: 'Add account',
        createRoute: accountRoute(kind: GroupKind.card),
        helpId: 'accounts-add',
      ),
      Prereq(
        need: const Need.account(kinds: fundingKinds),
        missingText: 'Add the bank account you pay the card from.',
        createLabel: 'Add account',
        createRoute: accountRoute(kind: GroupKind.bank),
        helpId: 'accounts-add',
      ),
    ],
    OrbitFeature.budget => [_category(TxType.expense)],
    OrbitFeature.goal => [_account()],
    OrbitFeature.investmentSetup => [
      _module(OrbitModule.investments),
      // F5 rework (R.11, approved by R1 for F8): a platform creates its own accounts; only its default bank is needed.
      _inrAccount(kind: GroupKind.bank, what: 'bank account to fund it'),
    ],
    OrbitFeature.investmentBuy || OrbitFeature.sipIpo => [
      _module(OrbitModule.investments),
      _platform(assetKind),
    ],
    OrbitFeature.investmentSell => [
      _module(OrbitModule.investments),
      const Prereq(
        need: Need.holding(),
        missingText: 'You have nothing to sell yet.',
        createLabel: 'Record a buy',
        createRoute: 'investments',
        helpId: 'investments-setup',
      ),
    ],
    OrbitFeature.realTrading => [
      _module(OrbitModule.trading),
      Prereq(
        need: const Need.account(currency: IndiaMarket.currency),
        missingText: 'Trading follows Indian market rules. Add an ${IndiaMarket.currency} account first.',
        createLabel: 'Add account',
        createRoute: accountRoute(currency: IndiaMarket.currency),
        helpId: 'features',
      ),
    ],
    OrbitFeature.splitBill => [
      _module(OrbitModule.shared),
      _account(),
      const Prereq(
        need: Need.person(),
        missingText: 'Add the people you share with first.',
        createLabel: 'Add person',
        createRoute: 'people/new/person',
        helpId: 'features',
      ),
    ],
    OrbitFeature.captureReview => [_module(OrbitModule.capture)],
    OrbitFeature.agents => [_module(OrbitModule.agents)],
  };

  /// The prerequisites [feature] still lacks, in order. When a module is off, only that is reported:
  /// turning it on comes before anything else.
  static List<Prereq> missing(OrbitFeature feature, PrereqFacts facts, {String assetKind = 'stock'}) {
    final all = of(feature, assetKind: assetKind);
    final off = all.where((p) => p.need is ModuleNeed && !facts.meets(p.need)).toList();
    if (off.isNotEmpty) return off;
    return [
      for (final p in all)
        if (!facts.meets(p.need)) p,
    ];
  }

  /// The empty-picker text for a field that lists what [need] matches (F1 `PickerEmpty`).
  static Prereq forField(Need need) => switch (need) {
    AccountNeed(:final kinds, :final currency) => Prereq(
      need: need,
      missingText: currency == IndiaMarket.currency && kinds != null && kinds.contains(GroupKind.investment)
          ? 'Investments follow Indian market rules. Add an ${IndiaMarket.currency} investment account.'
          : kinds != null && kinds.contains(GroupKind.investment)
          ? 'You need a broker account first.'
          : 'You need an account first.',
      createLabel: 'Add account',
      createRoute: accountRoute(kind: kinds?.first, currency: currency),
      helpId: 'accounts-add',
    ),
    CategoryNeed(:final type) => _category(type),
    PlatformNeed(:final assetKind) => _platform(assetKind),
    ModuleNeed(:final module) => _module(module),
    HoldingNeed() => of(OrbitFeature.investmentSell).last,
    PersonNeed() => of(OrbitFeature.splitBill).last,
  };
}
