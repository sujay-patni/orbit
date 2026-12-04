import 'package:orbit/core/utils/checked_math.dart';
import 'package:orbit/core/utils/collections.dart';
import 'package:orbit/core/utils/dates.dart';
import 'package:orbit/core/utils/exact_decimal.dart';
import 'package:orbit/features/trading/domain/engine/fill.dart';
import 'package:orbit/features/trading/domain/engine/position_matcher.dart';

/// Review metrics (PLAN §1 "Journal and review"). The unit is one closed position (flat to flat), counted in
/// the period of the day it closed, by its net result after all its charges. Real and paper are reviewed
/// separately; this class never mixes sources, it only sees what it is given. Pure Dart.
class ReviewMetrics {
  const ReviewMetrics._({
    required this.trades,
    required this.wins,
    required this.losses,
    required this.grossPaise,
    required this.chargesPaise,
    required this.netPaise,
    required this.winTotalPaise,
    required this.lossTotalPaise,
    required this.largestWinPaise,
    required this.largestLossPaise,
    required this.worstLosingRun,
    required this.worstLosingRunPaise,
  });

  final int trades, wins, losses;
  final int grossPaise, chargesPaise, netPaise;

  /// Sum of winning nets (≥ 0) and of losing nets (≤ 0).
  final int winTotalPaise, lossTotalPaise;

  /// Null when there is no win / no loss. A loss is negative.
  final int? largestWinPaise, largestLossPaise;

  /// Longest run of consecutive losing positions (by close time) and what it lost in total (≤ 0).
  final int worstLosingRun, worstLosingRunPaise;

  int get breakeven => trades - wins - losses;

  /// Wins / trades in percent, one decimal; null with no trades.
  ExactDecimal? get winRatePercent => trades == 0
      ? null
      : ExactDecimal.fromInt(wins * 100).divideToScale(ExactDecimal.fromInt(trades), 1, Rounding.halfUp);

  int? get averageWinPaise => wins == 0 ? null : _avg(winTotalPaise, wins);
  int? get averageLossPaise => losses == 0 ? null : _avg(lossTotalPaise, losses);

  /// Winning total / |losing total|, two decimals; null with no losses.
  ExactDecimal? get profitFactor => lossTotalPaise == 0
      ? null
      : ExactDecimal.fromInt(winTotalPaise).divideToScale(ExactDecimal.fromInt(-lossTotalPaise), 2, Rounding.halfUp);

  static int _avg(int total, int n) =>
      ExactDecimal.fromInt(total).divideToScale(ExactDecimal.fromInt(n), 0, Rounding.halfUp).toIntExact();

  static const empty = ReviewMetrics._(
    trades: 0,
    wins: 0,
    losses: 0,
    grossPaise: 0,
    chargesPaise: 0,
    netPaise: 0,
    winTotalPaise: 0,
    lossTotalPaise: 0,
    largestWinPaise: null,
    largestLossPaise: null,
    worstLosingRun: 0,
    worstLosingRunPaise: 0,
  );

  /// [closed] must be ordered by close time.
  static ReviewMetrics of(List<Position> closed) {
    var wins = 0, losses = 0, gross = 0, charges = 0, net = 0, winTotal = 0, lossTotal = 0;
    int? largestWin, largestLoss;
    var run = 0, runPaise = 0, worstRun = 0, worstRunPaise = 0;
    for (final p in closed) {
      final n = p.realisedNetPaise;
      gross = addExact(gross, p.realisedGrossPaise);
      charges = addExact(charges, p.chargesPaise);
      net = addExact(net, n);
      if (n > 0) {
        wins++;
        winTotal = addExact(winTotal, n);
        if (largestWin == null || n > largestWin) largestWin = n;
        run = 0;
        runPaise = 0;
      } else if (n < 0) {
        losses++;
        lossTotal = addExact(lossTotal, n);
        if (largestLoss == null || n < largestLoss) largestLoss = n;
        run++;
        runPaise = addExact(runPaise, n);
        if (run > worstRun || (run == worstRun && runPaise < worstRunPaise)) {
          worstRun = run;
          worstRunPaise = runPaise;
        }
      }
      // Break-even positions neither extend nor end a losing run.
    }
    return ReviewMetrics._(
      trades: closed.length,
      wins: wins,
      losses: losses,
      grossPaise: gross,
      chargesPaise: charges,
      netPaise: net,
      winTotalPaise: winTotal,
      lossTotalPaise: lossTotal,
      largestWinPaise: largestWin,
      largestLossPaise: largestLoss,
      worstLosingRun: worstRun,
      worstLosingRunPaise: worstRunPaise,
    );
  }
}

class TradingReport {
  const TradingReport(this.all, this.byKind, this.byTag);
  final ReviewMetrics all;

  /// Only kinds that had a closed position.
  final Map<TradeKind, ReviewMetrics> byKind;

  /// Tag → metrics of positions carrying it (a position with two tags counts in both). Sorted by tag.
  final Map<String, ReviewMetrics> byTag;
}

abstract final class TradingReview {
  /// Positions that closed between [from] and [to] (both days inclusive, local time), optionally narrowed by
  /// [where]. [tagsOf] gives a position's journal tags.
  static TradingReport report(
    Iterable<Position> positions, {
    required LocalDate from,
    required LocalDate to,
    Set<String> Function(Position)? tagsOf,
    bool Function(Position)? where,
  }) {
    final closed = sortedStable(
      positions.where((p) {
        final at = p.closedAt;
        if (at == null || (where != null && !where(p))) return false;
        final day = LocalDate.fromEpochMs(at);
        return !day.isBefore(from) && !day.isAfter(to);
      }),
      PositionMatcher.closedPositionOrder,
    );
    final byKind = <TradeKind, ReviewMetrics>{
      for (final e in groupByOrdered(closed, (Position p) => tradeKindOf(p.contract, p.product)).entries)
        e.key: ReviewMetrics.of(e.value),
    };
    final tagged = <String, List<Position>>{};
    if (tagsOf != null) {
      for (final p in closed) {
        for (final t in tagsOf(p)) {
          tagged.putIfAbsent(t, () => []).add(p);
        }
      }
    }
    final tags = tagged.keys.toList()..sort();
    return TradingReport(
      ReviewMetrics.of(closed),
      Map.unmodifiable(byKind),
      Map.unmodifiable({for (final t in tags) t: ReviewMetrics.of(tagged[t]!)}),
    );
  }

  /// Charges of fills made between [from] and [to] (inclusive days), whether or not their position closed.
  static int chargesPaid(Iterable<Fill> fills, {required LocalDate from, required LocalDate to}) => fills
      .where((f) {
        final day = LocalDate.fromEpochMs(f.at);
        return !day.isBefore(from) && !day.isAfter(to);
      })
      .fold(0, (s, f) => addExact(s, f.charges.total));
}
