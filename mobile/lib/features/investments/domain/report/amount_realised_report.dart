/// Recorded redemptions of holdings whose units and purchase lots are unknown.
library;

import 'package:orbit/core/utils/checked_math.dart';
import 'package:orbit/core/utils/dates.dart';
import 'package:orbit/core/utils/exact_decimal.dart';
import 'package:orbit/features/investments/domain/investment_ledger.dart';
import 'package:orbit/features/investments/domain/investment_model.dart';
import 'package:orbit/features/investments/domain/posting.dart';
import 'package:orbit/shared/ledger/domain/models.dart';

sealed class AmountRealisedReport {
  const AmountRealisedReport();

  /// Validate the whole snapshot before exposing recorded figures, as UnitRealisedReport does.
  static AmountRealisedReport of(
    InvestmentSnapshot snapshot,
    OrbitData ledger,
    String instrumentId,
  ) {
    final instruments = snapshot.instruments.where((i) => i.id == instrumentId).toList();
    if (instruments.length != 1) {
      return const AmountRealisedUnavailable(
        'Investment is missing or duplicated',
      );
    }
    if (instruments.single.mode != HoldingMode.amount) {
      return const AmountRealisedUnavailable(
        'This report requires an amount-only investment',
      );
    }
    try {
      if (InvestmentLedger.validate(snapshot, ledger).isNotEmpty) {
        return const AmountRealisedUnavailable(
          'Investment records need attention',
        );
      }
      final trades = snapshot.trades.where((t) => !t.trashed && t.instrumentId == instrumentId).toList()
        ..sort(
          (a, b) => a.at != b.at ? a.at.compareTo(b.at) : a.seq.compareTo(b.seq),
        );
      final redemptions = <AmountRealisedRedemption>[];
      final contributions = <AmountRealisedAdjustment>[], writeOffs = <AmountRealisedAdjustment>[];
      for (final trade in trades) {
        final links = List<LegLink>.unmodifiable(trade.legs);
        final on = LocalDate.fromEpochMs(trade.at);
        if (trade.legs.any((l) => l.role == PostingRole.contribution)) {
          contributions.add(
            AmountRealisedAdjustment(trade.id, on, trade.grossPaise, links),
          );
        } else if (isWriteOff(trade)) {
          writeOffs.add(
            AmountRealisedAdjustment(trade.id, on, -trade.grossPaise, links),
          );
        } else if (trade.side == TradeSide.sell) {
          final gross = trade.brokerPnlPaise!; // Required by canonical amount-mode validation.
          final hasPnl = links.any(
            (l) => l.role == PostingRole.realisedGain || l.role == PostingRole.realisedLoss,
          );
          final knownCharges = trade.chargesPaise == 0 || links.any((l) => l.role == PostingRole.sellCharges)
              ? trade.chargesPaise
              : null;
          final recorded = gross == 0 || hasPnl ? gross : null;
          // Check arithmetic here, so an unrepresentable limited net yields Unavailable too.
          final lessCharges = recorded == null || knownCharges == null ? null : subtractExact(recorded, knownCharges);
          redemptions.add(
            AmountRealisedRedemption(
              tradeId: trade.id,
              redeemedOn: on,
              brokerPnlPaise: gross,
              saleValuePaise: trade.grossPaise,
              brokerNetPnlPaise: trade.brokerNetPnlPaise,
              brokerGrossPaise: trade.brokerGrossPaise,
              brokerChargesPaise: trade.brokerChargesPaise,
              chargesPaise: trade.chargesPaise,
              recordedGrossPaise: recorded,
              recordedSellChargesPaise: knownCharges,
              recordedGrossLessKnownSellChargesPaise: lessCharges,
              entryLinks: links,
            ),
          );
        }
      }
      return AmountRealisedReady(
        List.unmodifiable(redemptions),
        List.unmodifiable(contributions),
        List.unmodifiable(writeOffs),
      );
    } on FormatException {
      return const AmountRealisedUnavailable(
        'Investment records contain an invalid number',
      );
    } on OverflowError {
      return const AmountRealisedUnavailable(
        'Investment amounts cannot be calculated',
      );
    } on ArithmeticException {
      return const AmountRealisedUnavailable(
        'Investment amounts cannot be calculated',
      );
    } on ArgumentError {
      return const AmountRealisedUnavailable(
        'Investment records contain an invalid value',
      );
    }
  }
}

class AmountRealisedUnavailable extends AmountRealisedReport {
  const AmountRealisedUnavailable(this.reason);
  final String reason;
}

class AmountRealisedReady extends AmountRealisedReport {
  const AmountRealisedReady(
    this.redemptions,
    this.contributions,
    this.writeOffs,
  );
  final List<AmountRealisedRedemption> redemptions;

  /// Adjustments only, never mixed into redemption P/L.
  final List<AmountRealisedAdjustment> contributions, writeOffs;
}

class AmountRealisedRedemption {
  const AmountRealisedRedemption({
    required this.tradeId,
    required this.redeemedOn,
    required this.brokerPnlPaise,
    required this.saleValuePaise,
    required this.brokerNetPnlPaise,
    required this.brokerGrossPaise,
    required this.brokerChargesPaise,
    required this.chargesPaise,
    required this.recordedGrossPaise,
    required this.recordedSellChargesPaise,
    required this.recordedGrossLessKnownSellChargesPaise,
    required this.entryLinks,
  });
  final String tradeId;
  final LocalDate redeemedOn;

  /// Saved broker figures, including unlinked gross and display-only comparators. Never recalculated.
  final int brokerPnlPaise;
  final int? brokerNetPnlPaise, brokerGrossPaise, brokerChargesPaise;

  /// Recorded redemption proceeds, kept separate from optional broker comparators.
  final int saleValuePaise;
  final int chargesPaise;

  /// Null means a nonzero broker figure lacks a recorded P/L entry; zero needs no such entry.
  final int? recordedGrossPaise;

  /// Ledger-backed sale charges only, or null when a positive saved total lacks a charge link.
  final int? recordedSellChargesPaise;

  /// ONLY recorded gross less the known saved sale charges. Purchase charges and lifetime net
  /// remain unknown; broker net is an independent display-only comparator.
  final int? recordedGrossLessKnownSellChargesPaise;
  final List<LegLink> entryLinks;
  Set<String> get entryIds => Set.unmodifiable(entryLinks.map((l) => l.txId));
  bool get recordedEntryMissing => recordedGrossPaise == null;
  bool get recordedChargesEntryMissing => recordedSellChargesPaise == null;
}

class AmountRealisedAdjustment {
  const AmountRealisedAdjustment(
    this.tradeId,
    this.on,
    this.signedAmountPaise,
    this.entryLinks,
  );
  final String tradeId;
  final LocalDate on;

  /// Contribution is positive; write-off is negative. This is not redemption P/L.
  final int signedAmountPaise;
  final List<LegLink> entryLinks;
  Set<String> get entryIds => Set.unmodifiable(entryLinks.map((l) => l.txId));
}
