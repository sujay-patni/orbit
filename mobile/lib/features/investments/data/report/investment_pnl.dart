/// Pure INR period report. Booked charges use saved ledger dates/links, not lot attribution.
library;

import 'package:orbit/core/utils/checked_math.dart';
import 'package:orbit/core/utils/collections.dart';
import 'package:orbit/core/utils/dates.dart';
import 'package:orbit/core/utils/exact_decimal.dart';
import 'package:orbit/core/utils/india_market.dart';
import 'package:orbit/features/investments/data/investment_legs.dart';
import 'package:orbit/features/investments/domain/investment_ledger.dart';
import 'package:orbit/features/investments/domain/investment_model.dart';
import 'package:orbit/features/investments/domain/report/amount_realised_report.dart';
import 'package:orbit/features/investments/domain/report/ipo_realised_report.dart';
import 'package:orbit/features/investments/domain/report/realised_report.dart';
import 'package:orbit/shared/ledger/domain/models.dart';

sealed class InvestmentPnl {
  const InvestmentPnl();

  static InvestmentPnl summary(
    InvestmentSnapshot snapshot,
    OrbitData ledger,
    LocalDate from,
    LocalDate toInclusive,
  ) {
    if (toInclusive.isBefore(from)) {
      return const InvestmentPnlUnavailable('End date precedes start date');
    }
    try {
      if (ledger.txs.map((t) => t.id).toSet().length != ledger.txs.length ||
          InvestmentLedger.validate(snapshot, ledger).isNotEmpty) {
        return const InvestmentPnlUnavailable(
          'Investment records need attention',
        );
      }
      bool inside(LocalDate on) => !on.isBefore(from) && !on.isAfter(toInclusive);
      final legs = InvestmentLegs.index(snapshot);
      final sales = <InvestmentPnlSale>[];
      final trades = {for (final t in snapshot.trades) t.id: t};
      for (final instrument in snapshot.instruments) {
        if (instrument.mode == HoldingMode.units) {
          final report = UnitRealisedReport.of(snapshot, ledger, instrument.id);
          if (report is! UnitRealisedReady) {
            throw const _PnlInvalid();
          }
          for (final sale in report.sales.where((s) => inside(s.soldOn))) {
            final trade = trades[sale.tradeId]!;
            sales.add(
              InvestmentPnlSale._(
                instrument.id,
                sale.soldOn,
                _tradeOwners(trade, legs),
                unitSale: sale,
                converted: trade.origin == TradeOrigin.converted,
              ),
            );
          }
        } else {
          final report = AmountRealisedReport.of(
            snapshot,
            ledger,
            instrument.id,
          );
          if (report is! AmountRealisedReady) {
            throw const _PnlInvalid();
          }
          for (final sale in report.redemptions.where(
            (s) => inside(s.redeemedOn),
          )) {
            sales.add(
              InvestmentPnlSale._(
                instrument.id,
                sale.redeemedOn,
                _tradeOwners(trades[sale.tradeId]!, legs),
                redemption: sale,
              ),
            );
          }
        }
        if (snapshot.ipos.any((a) => a.instrumentId == instrument.id)) {
          final report = IpoRealisedReport.of(snapshot, ledger, instrument.id);
          if (report is! IpoRealisedReady) {
            throw const _PnlInvalid();
          }
          for (final sale in report.sales.where((s) => inside(s.soldOn))) {
            sales.add(
              InvestmentPnlSale._(
                instrument.id,
                sale.soldOn,
                List.unmodifiable([
                  for (final id in sale.entryIds)
                    ...legs
                        .ownersOf(id)
                        .where(
                          (o) => o.ipoId == sale.applicationId && o.ipoEventId == sale.saleEventId,
                        ),
                ]),
                ipoSale: sale,
              ),
            );
          }
        }
      }
      final booked = <InvestmentPnlBookedEntry>[], adjustments = <InvestmentPnlBookedEntry>[];
      const roles = {
        InvestmentLegRole.buyCharges,
        InvestmentLegRole.sellCharges,
        InvestmentLegRole.contribution,
        InvestmentLegRole.writeOff,
        InvestmentLegRole.ipoAdjustment,
      };
      final txs = {for (final tx in ledger.txs) tx.id: tx};
      final seen = <String>{};
      for (final role in roles) {
        for (final id in legs.byRole[role]!) {
          if (!seen.add(id)) {
            throw const _PnlInvalid();
          }
          final tx = txs[id]!;
          final on = LocalDate.fromEpochMs(tx.date);
          if (!inside(on)) {
            continue;
          }
          final owners = legs.ownersOf(id);
          if (owners.any((o) => o.role != role)) {
            throw const _PnlInvalid();
          }
          // All-investments report: count the whole validated entry ONCE, retain every owner's part.
          final row = InvestmentPnlBookedEntry._(
            id,
            tx.date,
            on,
            role,
            tx.amount,
            role == InvestmentLegRole.contribution ? tx.amount : subtractExact(0, tx.amount),
            owners,
          );
          (role == InvestmentLegRole.buyCharges || role == InvestmentLegRole.sellCharges ? booked : adjustments).add(
            row,
          );
        }
      }
      return _finish(
        from,
        toInclusive,
        List.unmodifiable(
          sortedStable<InvestmentPnlSale>(sales, (a, b) => a.soldOn.compareTo(b.soldOn)),
        ),
        List.unmodifiable(sortedStable<InvestmentPnlBookedEntry>(booked, (a, b) => a.at.compareTo(b.at))),
        List.unmodifiable(
          sortedStable<InvestmentPnlBookedEntry>(adjustments, (a, b) => a.at.compareTo(b.at)),
        ),
      );
    } on _PnlInvalid {
      return const InvestmentPnlUnavailable(
        'Investment records need attention',
      );
    } on OverflowError {
      return const InvestmentPnlUnavailable(
        'Investment amounts cannot be calculated',
      );
    } on ArithmeticException {
      return const InvestmentPnlUnavailable(
        'Investment amounts cannot be calculated',
      );
    } on FormatException {
      return const InvestmentPnlUnavailable(
        'Investment records contain an invalid number',
      );
    } on ArgumentError {
      return const InvestmentPnlUnavailable(
        'Investment records contain an invalid value',
      );
    }
  }

  static List<LegOwner> _tradeOwners(Trade trade, InvestmentLegs legs) => List.unmodifiable([
    for (final link in trade.legs) ...legs.ownersOf(link.txId).where((o) => o.tradeId == trade.id),
  ]);

  static InvestmentPnl _finish(
    LocalDate from,
    LocalDate to,
    List<InvestmentPnlSale> sales,
    List<InvestmentPnlBookedEntry> charges,
    List<InvestmentPnlBookedEntry> adjustments,
  ) {
    int? completeSum(Iterable<int?> values) {
      final all = values.toList();
      if (all.any((v) => v == null)) {
        return null;
      }
      return all.fold<int>(0, (sum, v) => addExact(sum, v!));
    }

    int chargeSum(InvestmentLegRole role) =>
        charges.where((e) => e.role == role).fold(0, (sum, e) => addExact(sum, e.amountPaise));
    int adjustmentSum(InvestmentLegRole role) =>
        adjustments.where((e) => e.role == role).fold(0, (sum, e) => addExact(sum, e.signedAmountPaise));
    final recorded = completeSum(sales.map((s) => s.recordedGrossPaise));
    final recalculated = completeSum(
      sales.map((s) => s.recalculatedGrossPaise),
    );
    final buy = chargeSum(InvestmentLegRole.buyCharges), sell = chargeSum(InvestmentLegRole.sellCharges);
    final chargesTotal = addExact(buy, sell);
    final allocatedBuy = sales.fold(
          0,
          (sum, s) => addExact(sum, s.allocatedBuyChargesPaise),
        ),
        allocatedSell = sales.fold(
          0,
          (sum, s) => addExact(sum, s.allocatedSellChargesPaise),
        );
    return InvestmentPnlReady._(
      from: from,
      toInclusive: to,
      sales: sales,
      bookedCharges: charges,
      adjustments: adjustments,
      recordedGrossPaise: recorded,
      recalculatedGrossPaise: recalculated,
      differencePaise: recorded == null || recalculated == null ? null : subtractExact(recorded, recalculated),
      buyChargesBookedPaise: buy,
      sellChargesBookedPaise: sell,
      chargesBookedPaise: chargesTotal,
      saleAllocatedBuyChargesPaise: allocatedBuy,
      saleAllocatedSellChargesPaise: allocatedSell,
      saleAllocatedChargesPaise: addExact(allocatedBuy, allocatedSell),
      periodLedgerNetPaise: recorded == null ? null : subtractExact(recorded, chargesTotal),
      recalculatedPeriodLedgerNetPaise: recalculated == null ? null : subtractExact(recalculated, chargesTotal),
      contributionPaise: adjustmentSum(InvestmentLegRole.contribution),
      writeOffPaise: adjustmentSum(InvestmentLegRole.writeOff),
      ipoDifferencePaise: adjustmentSum(InvestmentLegRole.ipoAdjustment),
      missingRecordedSaleCount: sales.where((s) => s.recordedGrossPaise == null).length,
      missingRecalculatedSaleCount: sales.where((s) => s.recalculatedGrossPaise == null).length,
    );
  }
}

/// Period nets use ACTUAL booked charges in range. Sale-attributed charges remain on per-sale reports.
/// Nullable totals mean the whole figure is not known; no known-subset total is substituted.
class InvestmentPnlReady extends InvestmentPnl {
  const InvestmentPnlReady._({
    required this.from,
    required this.toInclusive,
    required this.sales,
    required this.bookedCharges,
    required this.adjustments,
    required this.recordedGrossPaise,
    required this.recalculatedGrossPaise,
    required this.differencePaise,
    required this.buyChargesBookedPaise,
    required this.sellChargesBookedPaise,
    required this.chargesBookedPaise,
    required this.saleAllocatedBuyChargesPaise,
    required this.saleAllocatedSellChargesPaise,
    required this.saleAllocatedChargesPaise,
    required this.periodLedgerNetPaise,
    required this.recalculatedPeriodLedgerNetPaise,
    required this.contributionPaise,
    required this.writeOffPaise,
    required this.ipoDifferencePaise,
    required this.missingRecordedSaleCount,
    required this.missingRecalculatedSaleCount,
  });
  final LocalDate from, toInclusive;
  final List<InvestmentPnlSale> sales;
  final List<InvestmentPnlBookedEntry> bookedCharges, adjustments;
  final int? recordedGrossPaise, recalculatedGrossPaise, differencePaise;

  /// D9 first number: linked charge entries BOOKED (dated) in the period, whatever sale they belong to.
  /// This is the only charge figure the period nets subtract (ruling 31).
  final int buyChargesBookedPaise, sellChargesBookedPaise, chargesBookedPaise;

  /// D9 second number: charges ALLOCATED to the sales in [sales] (sold in the period), summed from
  /// [InvestmentPnlSale.allocatedBuyChargesPaise] / [InvestmentPnlSale.allocatedSellChargesPaise].
  /// Shown next to [chargesBookedPaise] for comparison only: never subtracted from gross, never added to
  /// any net or profit line, and not a tax figure.
  final int saleAllocatedBuyChargesPaise, saleAllocatedSellChargesPaise, saleAllocatedChargesPaise;
  final int? periodLedgerNetPaise, recalculatedPeriodLedgerNetPaise;

  /// Separate signed adjustments (negative = expense). Write-offs and the IPO Difference are distinct
  /// figures with distinct entry lists; a consumer must not merge them into one row.
  final int contributionPaise, writeOffPaise, ipoDifferencePaise;
  List<InvestmentPnlBookedEntry> get writeOffEntries => List.unmodifiable(
    adjustments.where((e) => e.role == InvestmentLegRole.writeOff),
  );
  List<InvestmentPnlBookedEntry> get ipoAdjustmentEntries => List.unmodifiable(
    adjustments.where((e) => e.role == InvestmentLegRole.ipoAdjustment),
  );
  final int missingRecordedSaleCount, missingRecalculatedSaleCount;
  String get currency => IndiaMarket.currency;
  InvestmentChargeCoverage get chargesCoverage => InvestmentChargeCoverage.linkedLedgerEntriesOnly;
  // No tax/holding-term classification was supplied; never mistake unknown for classified zero.
  int? get shortTermGrossPaise => null;
  int? get longTermGrossPaise => null;
  int? get unknownGrossPaise => recordedGrossPaise;
  int get unclassifiedSaleCount => sales.length;

  /// Trading (intraday / F&O) is NOT part of this report. Its period row is owned by F2's trading feed and
  /// shown by F4 beside this report; this stays unavailable so no consumer adds trading in twice.
  InvestmentTradingState get trading => const InvestmentTradingUnavailable(
    'Real trading summary feed is not supplied',
  );
}

/// Only linked investment ledger charges. Unlinked/manual charges or full broker fees are NOT asserted complete.
enum InvestmentChargeCoverage { linkedLedgerEntriesOnly }

enum InvestmentPnlTerm { unknown }

class InvestmentPnlUnavailable extends InvestmentPnl {
  const InvestmentPnlUnavailable(this.reason);
  final String reason;
}

class InvestmentPnlSale {
  const InvestmentPnlSale._(
    this.instrumentId,
    this.soldOn,
    this.owners, {
    this.unitSale,
    this.redemption,
    this.ipoSale,
    this.converted = false,
  });
  final String instrumentId;
  final LocalDate soldOn;
  final List<LegOwner> owners;
  final UnitRealisedSale? unitSale;
  final AmountRealisedRedemption? redemption;
  final IpoRealisedSale? ipoSale;
  final bool converted;
  InvestmentPnlTerm get term => InvestmentPnlTerm.unknown;
  int? get recordedGrossPaise => unitSale != null
      ? unitSale!.recordedGrossPaise
      : redemption != null
      ? redemption!.recordedGrossPaise
      : ipoSale!.recordedGrossPaise;
  int? get recalculatedGrossPaise => unitSale?.recalculatedGrossPaise;

  /// Stable identity for links: the sell trade id (units / amount mode), or `ipo:<application>:<sale event>`.
  String get saleId =>
      unitSale?.tradeId ?? redemption?.tradeId ?? 'ipo:${ipoSale!.applicationId}:${ipoSale!.saleEventId}';

  /// The sell trade behind this sale; null for IPO sales (they have no trade).
  String? get tradeId => unitSale?.tradeId ?? redemption?.tradeId;

  /// Purchase charges Orbit allocates to this sale: FIFO share of the sold lots' buy charges (units).
  /// Amount-mode redemptions have no lots and IPO sales have no charge entries, so Orbit allocates none
  /// to them: 0 by definition, not an unknown amount.
  int get allocatedBuyChargesPaise => unitSale?.buyChargesPaise ?? 0;

  /// The sale's own saved charges (units and amount mode); IPO sales carry none.
  int get allocatedSellChargesPaise => unitSale?.sellChargesPaise ?? redemption?.chargesPaise ?? 0;
  Set<String> get entryIds => Set.unmodifiable(owners.map((o) => o.txId));
  Set<String> get pnlEntryIds => Set.unmodifiable(
    owners
        .where(
          (o) =>
              o.role == InvestmentLegRole.realisedGain ||
              o.role == InvestmentLegRole.realisedLoss ||
              o.role == InvestmentLegRole.ipoProfitOrLoss,
        )
        .map((o) => o.txId),
  );
}

class InvestmentPnlBookedEntry {
  const InvestmentPnlBookedEntry._(
    this.txId,
    this.at,
    this.bookedOn,
    this.role,
    this.amountPaise,
    this.signedAmountPaise,
    this.owners,
  );
  final String txId;
  final int at;
  final int amountPaise;
  final LocalDate bookedOn;
  final InvestmentLegRole role;

  /// Contribution positive; expense entries (charges, write-off, IPO Difference) negative.
  final int signedAmountPaise;
  final List<LegOwner> owners;
  Set<String> get entryIds => Set.unmodifiable([txId]);
}

sealed class InvestmentTradingState {
  const InvestmentTradingState();
}

class InvestmentTradingUnavailable extends InvestmentTradingState {
  const InvestmentTradingUnavailable(this.reason);
  final String reason;
}

class _PnlInvalid implements Exception {
  const _PnlInvalid();
}
