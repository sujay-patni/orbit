import 'package:orbit/core/utils/collections.dart';
import 'package:orbit/core/utils/exact_decimal.dart';
import 'package:orbit/features/investments/domain/investment_decimal.dart';

/// FIFO lots for one instrument held in units. Events are replayed in
/// (time, sequence) order; lots are always derived from trades, never stored.
sealed class FifoEvent {
  const FifoEvent(this.tradeId, this.at, this.seq, this.quantity);
  final String tradeId;
  final int at, seq;
  final ExactDecimal quantity;
}

/// A purchase. [costPaise] is the ledger holding cost (gross, excluding separately expensed charges).
class FifoBuy extends FifoEvent {
  const FifoBuy(super.tradeId, super.at, super.seq, super.quantity, this.costPaise, [this.chargesPaise = 0]);
  final int costPaise;

  /// Buy charges, kept only for the optional broker-style average. Never part of ledger cost.
  final int chargesPaise;
}

class FifoSell extends FifoEvent {
  const FifoSell(super.tradeId, super.at, super.seq, super.quantity);
}

/// What remains of one purchase.
class Lot {
  const Lot(this.buyTradeId, this.at, this.seq, this.quantity, this.costPaise, this.chargesPaise);
  final String buyTradeId;
  final int at, seq;
  final ExactDecimal quantity;
  final int costPaise, chargesPaise;
  @override
  bool operator ==(Object other) =>
      other is Lot &&
      other.buyTradeId == buyTradeId &&
      other.at == at &&
      other.seq == seq &&
      other.quantity == quantity &&
      other.costPaise == costPaise &&
      other.chargesPaise == chargesPaise;
  @override
  int get hashCode => Object.hash(buyTradeId, at, seq, quantity, costPaise, chargesPaise);
}

/// Part of one lot consumed by one sale.
class Allocation {
  const Allocation(this.buyTradeId, this.quantity, this.costPaise, this.chargesPaise);
  final String buyTradeId;
  final ExactDecimal quantity;
  final int costPaise, chargesPaise;
  @override
  bool operator ==(Object other) =>
      other is Allocation &&
      other.buyTradeId == buyTradeId &&
      other.quantity == quantity &&
      other.costPaise == costPaise &&
      other.chargesPaise == chargesPaise;
  @override
  int get hashCode => Object.hash(buyTradeId, quantity, costPaise, chargesPaise);
}

class SaleResult {
  const SaleResult(this.sellTradeId, this.allocations);
  final String sellTradeId;
  final List<Allocation> allocations;
  int get costPaise => allocations.fold(0, (s, a) => s + a.costPaise);
}

sealed class FifoReplay {
  const FifoReplay();
}

class FifoOk extends FifoReplay {
  const FifoOk(this.lots, this.sales);
  final List<Lot> lots;
  final List<SaleResult> sales;
  ExactDecimal get quantity => lots.fold(ExactDecimal.zero, (a, l) => a + l.quantity);
  int get costPaise => lots.fold(0, (s, l) => s + l.costPaise);
  int get chargesPaise => lots.fold(0, (s, l) => s + l.chargesPaise);
}

/// A sale needs more than was held at that point (oversell, or a backdated change broke it).
class FifoOversold extends FifoReplay {
  const FifoOversold(this.sellTradeId, this.requested, this.available);
  final String sellTradeId;
  final ExactDecimal requested, available;
}

class FifoInvalid extends FifoReplay {
  const FifoInvalid(this.reason);
  final String reason;
}

abstract final class Fifo {
  static int order(FifoEvent a, FifoEvent b) {
    final c = a.at.compareTo(b.at);
    return c != 0 ? c : a.seq.compareTo(b.seq);
  }

  static FifoReplay replay(List<FifoEvent> events) {
    if (events.map((e) => '${e.at}/${e.seq}').toSet().length != events.length) {
      return const FifoInvalid('Two trades share the same time and sequence');
    }
    final open = <Lot>[];
    final sales = <SaleResult>[];
    for (final e in sortedStable(events, order)) {
      if (e.quantity.signum <= 0) return FifoInvalid('Trade ${e.tradeId} has no quantity');
      switch (e) {
        case FifoBuy():
          if (e.costPaise < 0 || e.chargesPaise < 0) return FifoInvalid('Trade ${e.tradeId} has negative cost');
          open.add(Lot(e.tradeId, e.at, e.seq, InvestmentDecimal.normalise(e.quantity), e.costPaise, e.chargesPaise));
        case FifoSell():
          final available = open.fold(ExactDecimal.zero, (a, l) => a + l.quantity);
          if (e.quantity > available) {
            return FifoOversold(
              e.tradeId,
              InvestmentDecimal.normalise(e.quantity),
              InvestmentDecimal.normalise(available),
            );
          }
          var need = e.quantity;
          final parts = <Allocation>[];
          while (need.signum > 0) {
            final lot = open.removeAt(0);
            if (need >= lot.quantity) {
              // Whole remaining lot: take its exact remaining cost so no residual is left behind.
              parts.add(Allocation(lot.buyTradeId, lot.quantity, lot.costPaise, lot.chargesPaise));
              need = need - lot.quantity;
            } else {
              final cost = InvestmentDecimal.share(lot.costPaise, need, lot.quantity);
              final charges = InvestmentDecimal.share(lot.chargesPaise, need, lot.quantity);
              parts.add(Allocation(lot.buyTradeId, InvestmentDecimal.normalise(need), cost, charges));
              open.insert(
                0,
                Lot(
                  lot.buyTradeId,
                  lot.at,
                  lot.seq,
                  InvestmentDecimal.normalise(lot.quantity - need),
                  lot.costPaise - cost,
                  lot.chargesPaise - charges,
                ),
              );
              need = ExactDecimal.zero;
            }
          }
          sales.add(SaleResult(e.tradeId, parts));
      }
    }
    return FifoOk(List.of(open), sales);
  }

  /// Weighted average cost per unit of what remains, in rupees. Display only.
  /// [includeCharges] gives the labelled broker-style average; it never changes ledger cost.
  static ExactDecimal? averagePrice(FifoOk book, {bool includeCharges = false, int scale = 4}) {
    final qty = book.quantity;
    if (qty.signum == 0) return null;
    final paise = book.costPaise + (includeCharges ? book.chargesPaise : 0);
    return ExactDecimal.fromInt(paise)
        .movePointLeft(InvestmentDecimal.minorDigits)
        .divideToScale(qty, scale, Rounding.halfUp);
  }
}
