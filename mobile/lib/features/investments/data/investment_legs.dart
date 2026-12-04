/// Which ledger entries belong to investments, and in what role (F8 "leg identity", R1 rulings 14, 18, 19).
///
/// Facts only, read from saved links (`Trade.legs`, `IpoEvent.txId` / `pnlTxId` / `tradeId`); never matched by
/// name, date or amount. F5's personal report applies [InvestmentLegs.outOfIncomeAndSpending]; F3, F4 and F7
/// read that report and keep no list of their own.
library;

import 'package:orbit/features/investments/data/investment_repository.dart';
import 'package:orbit/features/investments/domain/investment_model.dart';
import 'package:orbit/features/investments/domain/posting.dart';

/// The role of one entry. Trade roles mirror [PostingRole]; IPO events that are not trades have their own.
enum InvestmentLegRole {
  purchase,
  buyCharges,
  sale,
  realisedGain,
  realisedLoss,
  sellCharges,
  contribution,
  writeOff,

  /// Money blocked for an IPO application (transfer funding → IPO account).
  ipoBlock,

  /// IPO money returned (transfer IPO account → funding).
  ipoRefund,

  /// Sale money of shares kept in the IPO account (transfer out of the IPO account).
  ipoSale,

  /// Profit or loss entry of such a sale (income or expense on the IPO account).
  ipoProfitOrLoss,

  /// An unexplained "Difference" expense that settles what an IPO application still has outstanding.
  ipoAdjustment;

  static InvestmentLegRole ofPosting(PostingRole r) => switch (r) {
    PostingRole.purchase => purchase,
    PostingRole.buyCharges => buyCharges,
    PostingRole.sale => sale,
    PostingRole.realisedGain => realisedGain,
    PostingRole.realisedLoss => realisedLoss,
    PostingRole.sellCharges => sellCharges,
    PostingRole.ipoBlock => ipoBlock,
    PostingRole.ipoRefund => ipoRefund,
    PostingRole.contribution => contribution,
    PostingRole.writeOff => writeOff,
  };
}

/// One owner of an entry. An entry has several owners only when it backs several converted trades; then
/// [allocatedPaise] is this owner's part (null: the whole entry).
class LegOwner {
  const LegOwner({
    required this.txId,
    required this.role,
    this.tradeId,
    this.ipoId,
    this.ipoEventId,
    this.allocatedPaise,
  });
  final String txId;
  final InvestmentLegRole role;

  /// Set for trade legs (including an IPO allotment, which is a trade).
  final String? tradeId;

  /// Set for IPO event entries, with the event that holds the link.
  final String? ipoId, ipoEventId;
  final int? allocatedPaise;

  @override
  bool operator ==(Object other) =>
      other is LegOwner &&
      other.txId == txId &&
      other.role == role &&
      other.tradeId == tradeId &&
      other.ipoId == ipoId &&
      other.ipoEventId == ipoEventId &&
      other.allocatedPaise == allocatedPaise;
  @override
  int get hashCode => Object.hash(txId, role, tradeId, ipoId, ipoEventId, allocatedPaise);
  @override
  String toString() =>
      'LegOwner($txId, ${role.name}, trade: $tradeId, ipo: $ipoId/$ipoEventId, allocated: $allocatedPaise)';
}

class InvestmentLegs {
  InvestmentLegs._(this._owners);

  /// Roles whose entries are left out of income and spending everywhere (rulings 18, 19, 19.1a): profit,
  /// loss, IPO profit / loss, charges, write-offs and the IPO adjustment (blocked IPO money that never came
  /// back, written off like WRITE_OFF). CONTRIBUTION stays income (owner's D7). Purchase, sale and IPO
  /// money legs are transfers and never income or spending.
  static const outOfIncomeAndSpendingRoles = {
    InvestmentLegRole.realisedGain,
    InvestmentLegRole.realisedLoss,
    InvestmentLegRole.ipoProfitOrLoss,
    InvestmentLegRole.buyCharges,
    InvestmentLegRole.sellCharges,
    InvestmentLegRole.writeOff,
    InvestmentLegRole.ipoAdjustment,
  };

  /// Every entry owned by a live trade or an IPO application. Trashed trades are skipped: their entries
  /// sit in the recycle bin with them (same rule as `InvestmentLedger.ownedTxIds`).
  factory InvestmentLegs.index(InvestmentSnapshot s) {
    final owners = <String, List<LegOwner>>{};
    void add(LegOwner o) => (owners[o.txId] ??= []).add(o);
    for (final t in s.trades) {
      if (t.trashed) continue;
      for (final l in t.legs) {
        add(
          LegOwner(
            txId: l.txId,
            role: InvestmentLegRole.ofPosting(l.role),
            tradeId: t.id,
            allocatedPaise: l.allocatedPaise,
          ),
        );
      }
    }
    for (final a in s.ipos) {
      for (final e in a.events) {
        final role = switch (e.kind) {
          IpoEventKind.apply => InvestmentLegRole.ipoBlock,
          IpoEventKind.refund => InvestmentLegRole.ipoRefund,
          IpoEventKind.sell => InvestmentLegRole.ipoSale,
          IpoEventKind.adjust => InvestmentLegRole.ipoAdjustment,
          // An allotment's entries are its trade's legs, indexed above.
          IpoEventKind.allot => null,
        };
        if (role != null && e.txId != null) {
          add(
            LegOwner(txId: e.txId!, role: role, ipoId: a.id, ipoEventId: e.id),
          );
        }
        if (e.kind == IpoEventKind.sell && e.pnlTxId != null) {
          add(
            LegOwner(
              txId: e.pnlTxId!,
              role: InvestmentLegRole.ipoProfitOrLoss,
              ipoId: a.id,
              ipoEventId: e.id,
            ),
          );
        }
      }
    }
    return InvestmentLegs._({
      for (final e in owners.entries) e.key: List.unmodifiable(e.value),
    });
  }

  static final empty = InvestmentLegs._(const {});

  final Map<String, List<LegOwner>> _owners;

  /// Every entry id owned by investments.
  Iterable<String> get txIds => _owners.keys;

  /// Who owns [txId] and in what role; empty if investments do not own it.
  List<LegOwner> ownersOf(String txId) => _owners[txId] ?? const [];

  bool owns(String txId) => _owners.containsKey(txId);

  /// Entry ids by role. An entry shared by several converted trades appears once per role.
  late final Map<InvestmentLegRole, Set<String>> byRole = () {
    final m = {for (final r in InvestmentLegRole.values) r: <String>{}};
    for (final list in _owners.values) {
      for (final o in list) {
        m[o.role]!.add(o.txId);
      }
    }
    return {
      for (final e in m.entries) e.key: Set<String>.unmodifiable(e.value),
    };
  }();

  /// The one list of investment entries left out of income and spending (rulings 19.1).
  late final Set<String> outOfIncomeAndSpending = Set.unmodifiable({
    for (final e in _owners.entries)
      if (e.value.any((o) => outOfIncomeAndSpendingRoles.contains(o.role))) e.key,
  });
}

/// [InvestmentLegs] for a repository view, never confusing "not loaded" or "damaged" with "no entries".
sealed class InvestmentLegsState {
  const InvestmentLegsState();

  static InvestmentLegsState of(InvestmentView v) {
    if (!v.ready) return const InvestmentLegsLoading();
    if (v.error != null) return InvestmentLegsUnavailable(v.error!);
    return InvestmentLegsReady(InvestmentLegs.index(v.snapshot));
  }
}

class InvestmentLegsLoading extends InvestmentLegsState {
  const InvestmentLegsLoading();
}

class InvestmentLegsUnavailable extends InvestmentLegsState {
  const InvestmentLegsUnavailable(this.reason);
  final String reason;
}

class InvestmentLegsReady extends InvestmentLegsState {
  const InvestmentLegsReady(this.legs);
  final InvestmentLegs legs;
}
