/// Lot maturity for a unit holding (PLAN §1 item 3, §9 step 1): which open lots are short-term on a
/// date and the first date each becomes long-term. No tax figures (gates b and c are closed).
///
/// Boundary (RULES.md R6, owner's summary, accepted as working source 12 Nov 2026): long-term means
/// held for MORE than the period, so a sale on the anniversary is still short-term and the next day
/// is long-term. Counted in calendar dates. A lot bought on 29 Feb has its anniversary on 28 Feb
/// (month end) in a non-leap year; that clamp is Orbit's assumption, not a cited rule.
///
/// Which period applies depends on the investment's tax class, which Orbit does not store yet, so
/// the caller passes [HoldingTerm]. With no class the caller passes [HoldingTerm.unknown] and every
/// lot is reported with an unknown term, never guessed.
library;

import 'package:orbit/core/utils/dates.dart';
import 'package:orbit/core/utils/exact_decimal.dart';
import 'package:orbit/features/investments/domain/fifo.dart';
import 'package:orbit/features/investments/domain/investment_model.dart';
import 'package:orbit/features/investments/domain/report/realised_report.dart';
import 'package:orbit/shared/ledger/domain/models.dart';

enum HoldingTerm {
  /// Listed shares and equity-oriented funds: long-term after more than 12 months.
  months12(12),

  /// Other capital assets covered by the summary: long-term after more than 24 months.
  months24(24),

  /// Tax class not chosen or not supported: no maturity date.
  unknown(null);

  const HoldingTerm(this.months);
  final int? months;
}

sealed class LotMaturity {
  const LotMaturity();

  /// Gated by [UnitRealisedReport.of]: a damaged snapshot, an amount-only investment or an
  /// overflowing replay is unavailable, never an empty list.
  static LotMaturity of(
    InvestmentSnapshot snapshot,
    OrbitData ledger,
    String instrumentId, {
    required LocalDate asOf,
    required HoldingTerm term,
  }) {
    final report = UnitRealisedReport.of(snapshot, ledger, instrumentId);
    if (report is! UnitRealisedReady) {
      return LotMaturityUnavailable(
        (report as UnitRealisedUnavailable).reason,
      );
    }
    final lots = [
      for (final lot in report.openLots) _mature(lot, asOf, term.months),
    ];
    return LotMaturityReady(
      asOf: asOf,
      term: term,
      lots: List.unmodifiable(lots),
    );
  }
}

MaturingLot _mature(Lot lot, LocalDate asOf, int? months) {
  final boughtOn = LocalDate.fromEpochMs(lot.at);
  final longTermFrom = months == null ? null : boughtOn.plusMonths(months).plusDays(1);
  return MaturingLot(
    buyTradeId: lot.buyTradeId,
    boughtOn: boughtOn,
    quantity: lot.quantity,
    costPaise: lot.costPaise,
    buyChargesPaise: lot.chargesPaise,
    daysHeld: asOf.epochDay - boughtOn.epochDay,
    longTermFrom: longTermFrom,
    isLongTerm: longTermFrom == null ? null : asOf.epochDay >= longTermFrom.epochDay,
  );
}

/// For callers that compute asynchronously; never shown as an empty list.
class LotMaturityLoading extends LotMaturity {
  const LotMaturityLoading();
}

class LotMaturityUnavailable extends LotMaturity {
  const LotMaturityUnavailable(this.reason);
  final String reason;
}

class LotMaturityReady extends LotMaturity {
  const LotMaturityReady({
    required this.asOf,
    required this.term,
    required this.lots,
  });
  final LocalDate asOf;
  final HoldingTerm term;

  /// Open lots, oldest first (FIFO order).
  final List<MaturingLot> lots;

  /// Null when the term is unknown.
  ExactDecimal? get shortTermQuantity => term.months == null
      ? null
      : lots.where((l) => l.isLongTerm == false).fold<ExactDecimal>(ExactDecimal.zero, (a, l) => a + l.quantity);

  /// The next lot to turn long-term after [asOf], or null if none (or term unknown).
  MaturingLot? get nextToMature {
    for (final lot in lots) {
      if (lot.isLongTerm == false) return lot;
    }
    return null;
  }
}

class MaturingLot {
  const MaturingLot({
    required this.buyTradeId,
    required this.boughtOn,
    required this.quantity,
    required this.costPaise,
    required this.buyChargesPaise,
    required this.daysHeld,
    required this.longTermFrom,
    required this.isLongTerm,
  });
  final String buyTradeId;
  final LocalDate boughtOn;
  final ExactDecimal quantity;
  final int costPaise, buyChargesPaise, daysHeld;

  /// First date a sale of this lot is long-term; null when the term is unknown.
  final LocalDate? longTermFrom;

  /// Null when the term is unknown.
  final bool? isLongTerm;
}
