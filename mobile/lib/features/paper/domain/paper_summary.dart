import 'package:orbit/core/utils/checked_math.dart';
import 'package:orbit/core/utils/dates.dart';
import 'package:orbit/features/paper/domain/paper_engine.dart';
import 'package:orbit/features/paper/domain/paper_model.dart';
import 'package:orbit/features/trading/trading.dart' show MatchOk;

/// One practice portfolio's results for a period (F2 PLAN §6.4, the F4 "Practice — not real money" source).
/// Virtual money only: never totalled with, or counted as, real income, spending or investments.
sealed class PaperPeriodItem {
  const PaperPeriodItem(this.id, this.name);
  final String id, name;
}

/// A portfolio whose stored orders replay cleanly up to the period end.
class PaperPeriodRow extends PaperPeriodItem {
  const PaperPeriodRow({
    required String id,
    required String name,
    required this.kind,
    required this.cashPaise,
    required this.realisedGrossPaise,
    required this.realisedChargesPaise,
    required this.chargesPaise,
    required this.unrealisedPaise,
    required this.pricesAt,
    required this.tradeCount,
  }) : super(id, name);

  final PaperPortfolioKind kind;

  /// Virtual cash at the end of the period (after every order and cash event before then).
  final int cashPaise;

  /// Gross profit (+) or loss (−) of positions closed in the period, and the charges of those closes
  /// (both the opening and the closing side of each matched lot).
  final int realisedGrossPaise, realisedChargesPaise;

  /// Estimated charges of every order placed in the period, open or closed.
  final int chargesPaise;

  /// Profit or loss of positions still open at the period end at the last typed prices; null when a
  /// position has no price typed before the period end ([pricesAt] is then null too).
  final int? unrealisedPaise;

  /// When the newest price used for [unrealisedPaise] was typed (epoch ms); null with no open position.
  final int? pricesAt;

  /// Orders placed in the period.
  final int tradeCount;

  int get netRealisedPaise => subtractExact(realisedGrossPaise, realisedChargesPaise);
}

/// A portfolio whose orders cannot be replayed: shown as an error, never as zero.
class PaperPeriodDamaged extends PaperPeriodItem {
  const PaperPeriodDamaged(super.id, super.name, this.message);
  final String message;
}

abstract final class PaperSummary {
  static const damagedMessage = 'This practice portfolio could not be read';

  /// Every non-archived portfolio that existed by [end], for the days [start]..[end] (both included, local
  /// time), ordered by name. Reads the snapshot only; writes nothing.
  static List<PaperPeriodItem> forPeriod(PaperSnapshot s, LocalDate start, LocalDate end) {
    if (start.isAfter(end)) throw ArgumentError('The period starts after it ends');
    final from = start.toDateTime().millisecondsSinceEpoch;
    final until = DateTime(end.year, end.month, end.day + 1).millisecondsSinceEpoch;
    final portfolios = s.portfolios.values.where((p) => !p.archived && p.createdAt < until).toList()
      ..sort((a, b) {
        final c = a.name.compareTo(b.name);
        return c != 0 ? c : a.id.compareTo(b.id);
      });
    return [for (final p in portfolios) _one(s, p, from, until)];
  }

  static PaperPeriodItem _one(PaperSnapshot s, PaperPortfolio p, int from, int until) {
    try {
      final orders = [
        for (final o in s.ordersOf(p.id))
          if (o.fill.at < until) o,
      ];
      final result = PaperEngine.evaluate(
        kind: p.kind,
        startingCashPaise: p.startingCashPaise,
        orders: [for (final o in orders) o.order],
        defaultMarginPercent: p.defaultMarginPercent,
        cashEvents: [
          for (final c in s.cashOf(p.id))
            if (c.at < until) c.event,
        ],
      );
      if (result is! PaperBalance) return PaperPeriodDamaged(p.id, p.name, damagedMessage);
      var gross = 0, closeCharges = 0, charges = 0, count = 0;
      for (final o in orders) {
        if (o.fill.at < from) continue;
        charges = addExact(charges, o.fill.charges.total);
        count++;
      }
      for (final position in result.matched.positions) {
        for (final c in position.closes) {
          if (c.closedAt < from || c.closedAt >= until) continue;
          gross = addExact(gross, c.grossPaise);
          closeCharges = addExact(closeCharges, c.chargesPaise);
        }
      }
      final (unrealised, pricesAt) = _unrealised(s, p.id, result.matched, until);
      return PaperPeriodRow(
        id: p.id,
        name: p.name,
        kind: p.kind,
        cashPaise: result.cashPaise,
        realisedGrossPaise: gross,
        realisedChargesPaise: closeCharges,
        chargesPaise: charges,
        unrealisedPaise: unrealised,
        pricesAt: pricesAt,
        tradeCount: count,
      );
    } catch (_) {
      return PaperPeriodDamaged(p.id, p.name, damagedMessage);
    }
  }

  static (int?, int?) _unrealised(PaperSnapshot s, String portfolioId, MatchOk matched, int until) {
    final marks = s.markRecordsOf(portfolioId);
    var total = 0;
    int? newest;
    for (final position in matched.open) {
      final mark = marks[position.contract.key];
      if (mark == null || mark.at >= until) return (null, null);
      total = addExact(total, position.unrealisedGrossPaise(mark.price));
      if (newest == null || mark.at > newest) newest = mark.at;
    }
    return (total, newest);
  }
}
