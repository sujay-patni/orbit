/// What-if sell preview for a unit holding (PLAN §3.1). Replays the saved trades with one
/// hypothetical sale added and returns the lot table. Nothing is saved and
/// `InvestmentLedger.planTrade` is not used, so the preview is independent of how saving works.
/// No tax figures: tax gates (b) and (c) are still closed.
library;

import 'package:orbit/core/utils/dates.dart';
import 'package:orbit/core/utils/exact_decimal.dart';
import 'package:orbit/features/investments/domain/fifo.dart';
import 'package:orbit/features/investments/domain/investment_decimal.dart';
import 'package:orbit/features/investments/domain/investment_model.dart';
import 'package:orbit/features/investments/domain/report/realised_report.dart';
import 'package:orbit/shared/ledger/domain/models.dart';

sealed class SellPreview {
  const SellPreview();

  /// Uses [UnitRealisedReport.of] as the gate, so a damaged snapshot is unavailable rather than
  /// previewed. The hypothetical sale is placed at the start of [soldOn], after every saved trade
  /// of that day; recorded sales after that date must still be covered.
  static SellPreview of(
    InvestmentSnapshot snapshot,
    OrbitData ledger,
    String instrumentId, {
    required LocalDate soldOn,
    required ExactDecimal quantity,
    required int saleValuePaise,
    int sellChargesPaise = 0,
  }) {
    if (quantity.signum <= 0) {
      return const SellPreviewUnavailable('Enter a quantity above zero');
    }
    if (saleValuePaise < 0 || sellChargesPaise < 0) {
      return const SellPreviewUnavailable('Amounts cannot be negative');
    }
    final current = UnitRealisedReport.of(snapshot, ledger, instrumentId);
    if (current is UnitRealisedUnavailable) {
      return SellPreviewUnavailable(current.reason);
    }
    try {
      return _replay(
        snapshot,
        instrumentId,
        soldOn,
        quantity,
        saleValuePaise,
        sellChargesPaise,
      );
    } on FormatException {
      return const SellPreviewUnavailable(
        'Investment records contain an invalid number',
      );
    } on ArithmeticException {
      return const SellPreviewUnavailable(
        'Investment amounts cannot be calculated',
      );
    }
  }

  static const _previewId = '\u0000sell-preview';

  static SellPreview _replay(
    InvestmentSnapshot snapshot,
    String instrumentId,
    LocalDate soldOn,
    ExactDecimal quantity,
    int saleValuePaise,
    int sellChargesPaise,
  ) {
    final trades = snapshot.trades.where((t) => !t.trashed && t.instrumentId == instrumentId).toList();
    final at = soldOn.startOfDayEpochMs;
    final seq = trades.where((t) => t.at == at).fold(-1, (m, t) => t.seq > m ? t.seq : m) + 1;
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
      FifoSell(_previewId, at, seq, quantity),
    ]);
    if (replay is FifoOversold) {
      return replay.sellTradeId == _previewId
          ? SellPreviewUnavailable(
              'Only ${replay.available.toPlainString()} units are held on that date',
              availableQuantity: replay.available,
            )
          : const SellPreviewUnavailable(
              'This sale would leave a later recorded sale uncovered',
            );
    }
    if (replay is! FifoOk) {
      return const SellPreviewUnavailable(
        'Purchase lots do not cover the recorded sales',
      );
    }
    final ok = replay;
    final sale = ok.sales.singleWhere((s) => s.sellTradeId == _previewId);
    final byId = {for (final t in trades) t.id: t};
    var remainingQuantity = quantity;
    var proceeds = saleValuePaise;
    var charges = sellChargesPaise;
    final lots = <RealisedLot>[];
    for (final allocation in sale.allocations) {
      final boughtOn = LocalDate.fromEpochMs(byId[allocation.buyTradeId]!.at);
      // Shares come from the remaining totals so the last lot absorbs rounding; paise are conserved.
      final value = InvestmentDecimal.share(
        proceeds,
        allocation.quantity,
        remainingQuantity,
      );
      final charge = InvestmentDecimal.share(
        charges,
        allocation.quantity,
        remainingQuantity,
      );
      lots.add(
        RealisedLot(
          buyTradeId: allocation.buyTradeId,
          boughtOn: boughtOn,
          daysHeld: soldOn.epochDay - boughtOn.epochDay,
          quantity: allocation.quantity,
          costPaise: allocation.costPaise,
          buyChargesPaise: allocation.chargesPaise,
          saleValuePaise: value,
          sellChargesPaise: charge,
        ),
      );
      proceeds -= value;
      charges -= charge;
      remainingQuantity = remainingQuantity - allocation.quantity;
    }
    return SellPreviewReady(
      soldOn: soldOn,
      quantity: InvestmentDecimal.normalise(quantity),
      lots: List.unmodifiable(lots),
    );
  }
}

/// For callers that compute the preview asynchronously; never shown as zero.
class SellPreviewLoading extends SellPreview {
  const SellPreviewLoading();
}

class SellPreviewUnavailable extends SellPreview {
  const SellPreviewUnavailable(this.reason, {this.availableQuantity});
  final String reason;

  /// Set only when the requested quantity exceeds what is held on the sale date.
  final ExactDecimal? availableQuantity;
}

class SellPreviewReady extends SellPreview {
  const SellPreviewReady({
    required this.soldOn,
    required this.quantity,
    required this.lots,
  });
  final LocalDate soldOn;
  final ExactDecimal quantity;
  final List<RealisedLot> lots;
  int get costPaise => lots.fold(0, (s, l) => s + l.costPaise);
  int get saleValuePaise => lots.fold(0, (s, l) => s + l.saleValuePaise);
  int get grossPaise => saleValuePaise - costPaise;
  int get buyChargesPaise => lots.fold(0, (s, l) => s + l.buyChargesPaise);
  int get sellChargesPaise => lots.fold(0, (s, l) => s + l.sellChargesPaise);
  int get netPaise => grossPaise - buyChargesPaise - sellChargesPaise;
}
