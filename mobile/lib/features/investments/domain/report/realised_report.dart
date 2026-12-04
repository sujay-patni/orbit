/// Unit-sale drill-down derived from saved trades. This is not the period P/L or tax summary:
/// amount-only redemptions and IPO-account sales need their own read models.
library;

import 'package:orbit/core/utils/checked_math.dart';
import 'package:orbit/core/utils/dates.dart';
import 'package:orbit/core/utils/exact_decimal.dart';
import 'package:orbit/features/investments/domain/fifo.dart';
import 'package:orbit/features/investments/domain/investment_decimal.dart';
import 'package:orbit/features/investments/domain/investment_ledger.dart';
import 'package:orbit/features/investments/domain/investment_model.dart';
import 'package:orbit/features/investments/domain/posting.dart';
import 'package:orbit/shared/ledger/domain/models.dart';

sealed class UnitRealisedReport {
  const UnitRealisedReport();

  /// Uses the canonical ledger validator before exposing recorded figures. A damaged snapshot is
  /// unavailable, even if the damage is on another holding; callers must not turn it into zero.
  static UnitRealisedReport of(
    InvestmentSnapshot snapshot,
    OrbitData ledger,
    String instrumentId,
  ) {
    final instruments = snapshot.instruments.where((i) => i.id == instrumentId).toList();
    if (instruments.length != 1) {
      return const UnitRealisedUnavailable(
        'Investment is missing or duplicated',
      );
    }
    final instrument = instruments.single;
    if (instrument.mode != HoldingMode.units) {
      return const UnitRealisedUnavailable(
        'Purchase lots are not known for an amount-only investment',
      );
    }
    try {
      final issues = InvestmentLedger.validate(snapshot, ledger);
      if (issues.isNotEmpty) {
        return const UnitRealisedUnavailable(
          'Investment records need attention',
        );
      }
      return _replay(snapshot, instrumentId);
    } on FormatException {
      return const UnitRealisedUnavailable(
        'Investment records contain an invalid number',
      );
    } on OverflowError {
      return const UnitRealisedUnavailable(
        'Investment amounts cannot be calculated',
      );
    } on ArithmeticException {
      return const UnitRealisedUnavailable(
        'Investment amounts cannot be calculated',
      );
    } on ArgumentError {
      return const UnitRealisedUnavailable(
        'Investment records contain an invalid value',
      );
    }
  }

  static UnitRealisedReport _replay(
    InvestmentSnapshot snapshot,
    String instrumentId,
  ) {
    final trades = snapshot.trades.where((t) => !t.trashed && t.instrumentId == instrumentId).toList()
      ..sort(
        (a, b) => a.at != b.at ? a.at.compareTo(b.at) : a.seq.compareTo(b.seq),
      );
    final replay = Fifo.replay([
      for (final t in trades)
        if (t.side == TradeSide.buy)
          FifoBuy(
            t.id,
            t.at,
            t.seq,
            ExactDecimal.parse(t.quantity!),
            t.grossPaise,
            t.chargesPaise,
          )
        else
          FifoSell(t.id, t.at, t.seq, ExactDecimal.parse(t.quantity!)),
    ]);
    if (replay is! FifoOk) {
      return const UnitRealisedUnavailable(
        'Purchase lots do not cover the recorded sales',
      );
    }
    final byId = {for (final t in trades) t.id: t};
    final sales = <UnitRealisedSale>[], writeOffs = <UnitRealisedSale>[];
    for (final sale in replay.sales) {
      final trade = byId[sale.sellTradeId]!;
      final writeOff = isWriteOff(trade);
      final soldOn = LocalDate.fromEpochMs(trade.at);
      final quantity = ExactDecimal.parse(trade.quantity!);
      // Allocate from the remaining totals so rounded paise are conserved, including the last lot.
      var remainingQuantity = quantity;
      var proceeds = writeOff ? 0 : trade.grossPaise;
      var sellCharges = trade.chargesPaise;
      final parts = <RealisedLot>[];
      for (final allocation in sale.allocations) {
        final buy = byId[allocation.buyTradeId]!;
        final boughtOn = LocalDate.fromEpochMs(buy.at);
        final value = InvestmentDecimal.share(
          proceeds,
          allocation.quantity,
          remainingQuantity,
        );
        final charge = InvestmentDecimal.share(
          sellCharges,
          allocation.quantity,
          remainingQuantity,
        );
        parts.add(
          RealisedLot(
            buyTradeId: buy.id,
            boughtOn: boughtOn,
            daysHeld: soldOn.epochDay - boughtOn.epochDay,
            quantity: allocation.quantity,
            costPaise: allocation.costPaise,
            buyChargesPaise: allocation.chargesPaise,
            saleValuePaise: value,
            sellChargesPaise: charge,
          ),
        );
        proceeds = subtractExact(proceeds, value);
        sellCharges = subtractExact(sellCharges, charge);
        remainingQuantity = remainingQuantity - allocation.quantity;
      }
      final cost = sale.allocations.fold(
        0,
        (sum, a) => addExact(sum, a.costPaise),
      );
      final recalculated = subtractExact(writeOff ? 0 : trade.grossPaise, cost);
      final stored = writeOff ? subtractExact(0, trade.grossPaise) : trade.brokerPnlPaise ?? recalculated;
      final hasPnlLink = trade.legs.any(
        (l) => l.role == PostingRole.realisedGain || l.role == PostingRole.realisedLoss,
      );
      // Conversion deliberately allows a broker figure without a ledger leg. Keep that comparator,
      // but don't count it as recorded ledger P/L. Zero legitimately needs no P/L entry.
      final missing = !writeOff && stored != 0 && !hasPnlLink;
      final row = UnitRealisedSale(
        tradeId: trade.id,
        soldOn: soldOn,
        quantity: quantity,
        lots: List.unmodifiable(parts),
        recordedGrossPaise: missing ? null : stored,
        brokerPnlPaise: trade.brokerPnlPaise,
        recalculatedGrossPaise: recalculated,
        brokerNetPnlPaise: trade.brokerNetPnlPaise,
        entryIds: Set.unmodifiable(trade.legs.map((l) => l.txId)),
      );
      // Getters are lazy, so check the complete derived graph before publishing Ready.
      row._validateAmounts();
      (writeOff ? writeOffs : sales).add(row);
    }
    return UnitRealisedReady(
      List.unmodifiable(sales),
      List.unmodifiable(writeOffs),
      List.unmodifiable(replay.lots),
    );
  }
}

class UnitRealisedUnavailable extends UnitRealisedReport {
  const UnitRealisedUnavailable(this.reason);
  final String reason;
}

class UnitRealisedReady extends UnitRealisedReport {
  const UnitRealisedReady(this.sales, this.writeOffs, this.openLots);
  final List<UnitRealisedSale> sales;

  /// Adjustments, never mixed into realised P/L or tax.
  final List<UnitRealisedSale> writeOffs;
  final List<Lot> openLots;
}

class UnitRealisedSale {
  const UnitRealisedSale({
    required this.tradeId,
    required this.soldOn,
    required this.quantity,
    required this.lots,
    required this.recordedGrossPaise,
    required this.brokerPnlPaise,
    required this.recalculatedGrossPaise,
    required this.brokerNetPnlPaise,
    required this.entryIds,
  });
  final String tradeId;
  final LocalDate soldOn;
  final ExactDecimal quantity;
  final List<RealisedLot> lots;

  /// Null means a nonzero figure has no linked P/L entry. Never silently use zero for it.
  final int? recordedGrossPaise;

  /// The optional broker-reported gross comparator, kept even when it has no ledger link.
  final int? brokerPnlPaise;
  final int recalculatedGrossPaise;

  /// Display-only comparator. Never substituted into recorded or recalculated figures.
  final int? brokerNetPnlPaise;
  final Set<String> entryIds;
  bool get recordedEntryMissing => recordedGrossPaise == null;
  int? get differencePaise =>
      recordedGrossPaise == null ? null : subtractExact(recordedGrossPaise!, recalculatedGrossPaise);
  int get buyChargesPaise => lots.fold(0, (sum, l) => addExact(sum, l.buyChargesPaise));
  int get sellChargesPaise => lots.fold(0, (sum, l) => addExact(sum, l.sellChargesPaise));
  int get recalculatedSaleNetPaise => subtractExact(
    subtractExact(recalculatedGrossPaise, buyChargesPaise),
    sellChargesPaise,
  );
  int? get recordedSaleNetPaise => recordedGrossPaise == null
      ? null
      : subtractExact(
          subtractExact(recordedGrossPaise!, buyChargesPaise),
          sellChargesPaise,
        );

  /// Factory-created Ready values are immutable; checking these exact operations eagerly also
  /// makes subsequent lazy getters safe. RealisedLot is shared with preview: leave its public
  /// behavior unchanged here, but prove each Unit-produced lot gross/net representable.
  void _validateAmounts() {
    for (final lot in lots) {
      final gross = subtractExact(lot.saleValuePaise, lot.costPaise);
      subtractExact(
        subtractExact(gross, lot.buyChargesPaise),
        lot.sellChargesPaise,
      );
    }
    final buy = buyChargesPaise;
    final sell = sellChargesPaise;
    subtractExact(subtractExact(recalculatedGrossPaise, buy), sell);
    final recorded = recordedGrossPaise;
    if (recorded != null) {
      subtractExact(recorded, recalculatedGrossPaise);
      subtractExact(subtractExact(recorded, buy), sell);
    }
  }
}

class RealisedLot {
  const RealisedLot({
    required this.buyTradeId,
    required this.boughtOn,
    required this.daysHeld,
    required this.quantity,
    required this.costPaise,
    required this.buyChargesPaise,
    required this.saleValuePaise,
    required this.sellChargesPaise,
  });
  final String buyTradeId;
  final LocalDate boughtOn;
  final int daysHeld;
  final ExactDecimal quantity;
  final int costPaise, buyChargesPaise, saleValuePaise, sellChargesPaise;
  int get grossPaise => saleValuePaise - costPaise;
  int get netPaise => grossPaise - buyChargesPaise - sellChargesPaise;
}
