import 'package:orbit/core/utils/checked_math.dart';
import 'package:orbit/core/utils/exact_decimal.dart';
import 'package:orbit/features/trading/trading.dart'
    show
        ChargeTable,
        Charges,
        Direction,
        Fill,
        MatchInvalid,
        MatchOk,
        Position,
        PositionMatcher,
        Product,
        Segment,
        Side;

/// No ledger, database or runtime dependency: every amount here is virtual INR.
enum PaperPortfolioKind { investing, trading }

class PaperOrder {
  PaperOrder(this.fill, {this.openingMarginPaise}) : estimatedCharges = null;

  PaperOrder.estimate(
    Fill unpriced,
    ChargeTable table, {
    Charges? chargesOverride,
    this.openingMarginPaise,
  }) : estimatedCharges = table.estimate(unpriced),
       fill = unpriced.copyWith(
         charges: chargesOverride ?? table.estimate(unpriced),
       );

  final Fill fill;
  final Charges? estimatedCharges;

  /// Collateral for only the newly opened quantity, including the new side of a flip.
  /// Null uses the portfolio's percentage. Retained collateral is released pro rata.
  final int? openingMarginPaise;
}

/// Virtual cash added (positive) or withdrawn (negative) at a point in time.
class PaperCashEvent {
  const PaperCashEvent(this.id, this.at, this.amountPaise, {this.seq = 0});
  final String id;
  final int at, seq;
  final int amountPaise;
}

sealed class PaperResult {
  const PaperResult();
}

class PaperRefused extends PaperResult {
  const PaperRefused(this.orderId, this.message);
  final String? orderId;
  final String message;
}

class PaperBalance extends PaperResult {
  PaperBalance._({
    required this.cashPaise,
    required this.marginPaise,
    required this.shortSaleProceedsPaise,
    required this.chargesPaise,
    required this.matched,
  });

  final int cashPaise, marginPaise, shortSaleProceedsPaise, chargesPaise;
  final MatchOk matched;

  /// Short-sale proceeds cannot finance a second position or withdrawal.
  int get availablePaise => subtractExact(
    subtractExact(cashPaise, marginPaise),
    shortSaleProceedsPaise,
  );

  /// Cash plus marked assets/liabilities and futures P/L. Missing marks stay unknown.
  /// Collateral is blocked cash, so it is never subtracted again from portfolio value.
  int? valueAt(Map<String, ExactDecimal> marks) {
    var value = cashPaise;
    for (final p in matched.open) {
      final mark = marks[p.contract.key];
      if (mark == null) return null;
      if (mark.signum < 0) {
        throw ArgumentError('A practice price cannot be negative');
      }
      if (p.contract.segment == Segment.futures) {
        value = addExact(value, p.unrealisedGrossPaise(mark));
      } else {
        final movement = p.unrealisedGrossPaise(mark);
        final marked = p.direction == Direction.long
            ? addExact(p.openValuePaise, movement)
            : subtractExact(p.openValuePaise, movement);
        value = p.direction == Direction.long ? addExact(value, marked) : subtractExact(value, marked);
      }
    }
    return value;
  }
}

/// Replays one portfolio in execution order. An invalid historical order refuses the
/// entire calculation; callers must not turn damaged/unsupported data into empty cash.
///
/// Equity and option consideration moves virtual cash on every fill. Futures move
/// only realised gross P/L (no daily mark-to-market). All orders pay their own charges.
/// Futures and short positions require entered/default collateral; shorts also
/// reserve their sale proceeds. Investing portfolios allow long delivery equity only.
abstract final class PaperEngine {
  static PaperResult evaluate({
    required PaperPortfolioKind kind,
    required int startingCashPaise,
    required Iterable<PaperOrder> orders,
    required ExactDecimal defaultMarginPercent,
    Iterable<PaperCashEvent> cashEvents = const [],
  }) {
    if (startingCashPaise < 0) {
      return const PaperRefused(
        null,
        'Starting virtual cash cannot be negative',
      );
    }
    if (defaultMarginPercent.signum <= 0 || defaultMarginPercent > ExactDecimal.fromInt(100)) {
      return const PaperRefused(
        null,
        'Default margin must be more than 0% and at most 100%',
      );
    }
    final sorted = orders.toList()..sort((a, b) => PositionMatcher.order(a.fill, b.fill));
    // Cash events go before orders at the same time and sequence.
    final events = cashEvents.toList()
      ..sort((a, b) {
        final c = a.at.compareTo(b.at);
        return c != 0 ? c : a.seq.compareTo(b.seq);
      });
    var nextEvent = 0;
    final fills = <Fill>[];
    final slots = <String>{};
    final margins = <String, (ExactDecimal, int)>{};
    var cash = startingCashPaise, charges = 0;
    var matched = const MatchOk(<Position>[]);
    String? currentId;
    try {
      PaperRefused? applyEventsUpTo(int at, int seq) {
        while (nextEvent < events.length) {
          final e = events[nextEvent];
          if (e.at > at || (e.at == at && e.seq > seq)) return null;
          nextEvent++;
          currentId = e.id;
          if (e.amountPaise == 0) return PaperRefused(e.id, 'Enter an amount');
          cash = addExact(cash, e.amountPaise);
          if (_balance(cash, charges, matched, margins).availablePaise < 0) {
            return PaperRefused(e.id, 'Not enough available virtual cash to withdraw');
          }
        }
        return null;
      }

      for (final order in sorted) {
        final eventRefusal = applyEventsUpTo(order.fill.at, order.fill.seq);
        if (eventRefusal != null) return eventRefusal;
        final f = order.fill;
        currentId = f.id;
        final problem = f.problem;
        if (problem != null) return PaperRefused(f.id, problem);
        if (!slots.add('${f.at}/${f.seq}')) {
          return PaperRefused(
            f.id,
            'Practice orders need distinct execution times or sequence numbers',
          );
        }
        if (kind == PaperPortfolioKind.investing &&
            (f.contract.segment != Segment.equity || f.product != Product.carry)) {
          return PaperRefused(
            f.id,
            'Use delivery shares in an investing practice portfolio',
          );
        }
        if (kind == PaperPortfolioKind.trading && f.contract.segment == Segment.equity && f.product == Product.carry) {
          return PaperRefused(
            f.id,
            'Use an investing practice portfolio for delivery shares',
          );
        }
        Position? before;
        for (final p in matched.open) {
          if (p.contract.key == f.contract.key && p.product == f.product) {
            before = p;
          }
        }
        final sameSide = before == null || (before.direction == Direction.long) == (f.side == Side.buy);
        final openBefore = before?.openQuantity ?? ExactDecimal.zero;
        final opening = sameSide ? f.quantity : (f.quantity > openBefore ? f.quantity - openBefore : ExactDecimal.zero);
        if (kind == PaperPortfolioKind.investing && f.side == Side.sell && opening.signum > 0) {
          return PaperRefused(
            f.id,
            'An investing practice portfolio cannot sell more shares than it holds',
          );
        }
        final needsMargin = opening.signum > 0 && (f.contract.segment == Segment.futures || f.side == Side.sell);
        if (needsMargin) {
          final notional = (opening * f.price).movePointRight(2).setScale(0, Rounding.halfUp).toIntExact();
          final margin = order.openingMarginPaise ?? ChargeTable.percentOf(notional, defaultMarginPercent);
          if (margin <= 0) {
            return PaperRefused(f.id, 'Enter virtual margin greater than zero');
          }
          margins[f.id] = (opening, margin);
        } else if (order.openingMarginPaise != null) {
          return PaperRefused(
            f.id,
            'This order opens no position that needs margin',
          );
        }
        fills.add(f);
        final result = PositionMatcher.match(fills);
        if (result is MatchInvalid) {
          return PaperRefused(result.fillId, result.reason);
        }
        matched = result as MatchOk;
        if (f.contract.segment == Segment.futures) {
          for (final c in matched.closes.where((c) => c.closeFillId == f.id)) {
            cash = addExact(cash, c.grossPaise);
          }
        } else {
          cash = f.side == Side.buy ? subtractExact(cash, f.valuePaise) : addExact(cash, f.valuePaise);
        }
        cash = subtractExact(cash, f.charges.total);
        charges = addExact(charges, f.charges.total);
        final balance = _balance(cash, charges, matched, margins);
        if (cash < 0 || balance.availablePaise < 0) {
          return PaperRefused(
            f.id,
            'Not enough available virtual cash for this order and its margin',
          );
        }
      }
      final tailRefusal = applyEventsUpTo(1 << 62, 0);
      if (tailRefusal != null) return tailRefusal;
      return _balance(cash, charges, matched, margins);
    } on OverflowError {
      return PaperRefused(currentId, 'The practice amount is too large');
    } on ArithmeticException {
      return PaperRefused(currentId, 'The practice amount is too large');
    }
  }

  static PaperBalance _balance(
    int cash,
    int charges,
    MatchOk matched,
    Map<String, (ExactDecimal, int)> margins,
  ) {
    var margin = 0, proceeds = 0;
    for (final p in matched.open) {
      for (final lot in p.openLots) {
        final original = margins[lot.fillId];
        if (original != null) {
          final retained = (ExactDecimal.fromInt(original.$2) * lot.quantity)
              .divideToScale(original.$1, 0, Rounding.halfUp)
              .toIntExact();
          margin = addExact(margin, retained);
        }
        if (p.contract.segment != Segment.futures && p.direction == Direction.short) {
          proceeds = addExact(proceeds, lot.valuePaise);
        }
      }
    }
    return PaperBalance._(
      cashPaise: cash,
      marginPaise: margin,
      shortSaleProceedsPaise: proceeds,
      chargesPaise: charges,
      matched: matched,
    );
  }
}
