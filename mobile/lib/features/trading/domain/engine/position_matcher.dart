import 'package:orbit/core/utils/checked_math.dart';
import 'package:orbit/core/utils/collections.dart';
import 'package:orbit/core/utils/dates.dart';
import 'package:orbit/core/utils/exact_decimal.dart';
import 'package:orbit/features/investments/investments.dart' show InvestmentDecimal;
import 'package:orbit/features/trading/domain/engine/contract.dart';
import 'package:orbit/features/trading/domain/engine/fill.dart';

/// Matches fills into positions, FIFO per contract and product, long and short, with partial closes and
/// flips (PLAN §5.1). Positions and closes are always derived from fills, never stored. Pure Dart.
///
/// Money is split exactly: when a fill is part closing and part opening, or a lot is partly closed, the
/// value and charges are shared in proportion to quantity (half-up) and the remainder stays with the other
/// part, so no paisa is lost or counted twice.
enum Direction { long, short }

/// What remains of one opening fill.
class OpenLot {
  const OpenLot(this.fillId, this.at, this.seq, this.quantity, this.valuePaise, this.chargesPaise);
  final String fillId;
  final int at, seq;
  final ExactDecimal quantity;

  /// quantity × fill price, and this part's share of the fill's charges.
  final int valuePaise, chargesPaise;

  @override
  bool operator ==(Object other) =>
      other is OpenLot &&
      other.fillId == fillId &&
      other.at == at &&
      other.seq == seq &&
      other.quantity == quantity &&
      other.valuePaise == valuePaise &&
      other.chargesPaise == chargesPaise;
  @override
  int get hashCode => Object.hash(fillId, at, seq, quantity, valuePaise, chargesPaise);
  @override
  String toString() => 'OpenLot($fillId $quantity v$valuePaise c$chargesPaise)';
}

/// Part of one opening lot closed by one closing fill.
class MatchedLot {
  const MatchedLot(this.openFillId, this.openedAt, this.quantity, this.openValuePaise, this.openChargesPaise);
  final String openFillId;
  final int openedAt;
  final ExactDecimal quantity;
  final int openValuePaise, openChargesPaise;
}

/// One closing fill (or the closing part of a flipping fill) and what it matched.
class Close {
  const Close({
    required this.closeFillId,
    required this.closedAt,
    required this.closedSeq,
    required this.direction,
    required this.quantity,
    required this.matched,
    required this.closeValuePaise,
    required this.closeChargesPaise,
    required this.origin,
    required this.closeKind,
  });

  final String closeFillId;
  final int closedAt, closedSeq;

  /// The direction of the position being closed (a sell closes a long).
  final Direction direction;
  final ExactDecimal quantity;
  final List<MatchedLot> matched;
  final int closeValuePaise, closeChargesPaise;
  final FillOrigin origin;

  /// Options only.
  final CloseKind? closeKind;

  int get openedAt => matched.map((m) => m.openedAt).reduce((a, b) => a < b ? a : b);
  int get openValuePaise => matched.fold(0, (s, m) => addExact(s, m.openValuePaise));
  int get openChargesPaise => matched.fold(0, (s, m) => addExact(s, m.openChargesPaise));

  int get buyValuePaise => direction == Direction.long ? openValuePaise : closeValuePaise;
  int get sellValuePaise => direction == Direction.long ? closeValuePaise : openValuePaise;
  int get grossPaise => subtractExact(sellValuePaise, buyValuePaise);

  /// Opening charges of the matched lots plus this fill's closing charges.
  int get chargesPaise => addExact(openChargesPaise, closeChargesPaise);
  int get netPaise => subtractExact(grossPaise, chargesPaise);
}

/// A run of one contract and product from flat to flat. Its [id] is the id of the fill that opened it.
class Position {
  Position._(this.id, this.contract, this.product, this.direction, this.openedAt);

  final String id;
  final Contract contract;
  final Product product;
  final Direction direction;
  final int openedAt;
  int? _closedAt;
  int? _closedSeq;
  final List<String> _fillIds = [];
  final List<Close> _closes = [];
  final List<OpenLot> _lots = [];

  /// When the last unit was closed; null while open.
  int? get closedAt => _closedAt;
  int? get closedSeq => _closedSeq;
  bool get isOpen => _closedAt == null;
  List<String> get fillIds => List.unmodifiable(_fillIds);
  List<Close> get closes => List.unmodifiable(_closes);
  List<OpenLot> get openLots => List.unmodifiable(_lots);

  ExactDecimal get openQuantity => InvestmentDecimal.normalise(_lots.fold(ExactDecimal.zero, (a, l) => a + l.quantity));
  ExactDecimal get closedQuantity =>
      InvestmentDecimal.normalise(_closes.fold(ExactDecimal.zero, (a, c) => a + c.quantity));

  int get realisedGrossPaise => _closes.fold(0, (s, c) => addExact(s, c.grossPaise));

  /// Charges on closed quantity (opening share + closing).
  int get realisedChargesPaise => _closes.fold(0, (s, c) => addExact(s, c.chargesPaise));
  int get realisedNetPaise => _closes.fold(0, (s, c) => addExact(s, c.netPaise));

  /// Opening charges of what is still open.
  int get openChargesPaise => _lots.fold(0, (s, l) => addExact(s, l.chargesPaise));
  int get openValuePaise => _lots.fold(0, (s, l) => addExact(s, l.valuePaise));

  /// Every charge belonging to this position so far.
  int get chargesPaise => addExact(realisedChargesPaise, openChargesPaise);

  /// Gross profit of the open quantity at [mark] (rupees per unit). Zero when flat.
  int unrealisedGrossPaise(ExactDecimal mark) {
    if (_lots.isEmpty) return 0;
    final markValue = _lots.fold(0, (s, l) => addExact(s, InvestmentDecimal.grossPaise(l.quantity, mark)));
    return direction == Direction.long
        ? subtractExact(markValue, openValuePaise)
        : subtractExact(openValuePaise, markValue);
  }

  /// Average open price in rupees per unit (display only).
  ExactDecimal? averageOpenPrice({int scale = 4}) {
    final q = openQuantity;
    if (q.signum == 0) return null;
    return ExactDecimal.fromInt(openValuePaise)
        .movePointLeft(InvestmentDecimal.minorDigits)
        .divideToScale(q, scale, Rounding.halfUp);
  }

  /// Only for intraday positions: still open after the day it was opened (PLAN §5.2, "needs review").
  /// Orbit never converts it.
  bool needsReview(LocalDate today) =>
      isOpen && product == Product.intraday && LocalDate.fromEpochMs(openedAt).isBefore(today);
}

sealed class MatchResult {
  const MatchResult();
}

class MatchOk extends MatchResult {
  const MatchOk(this.positions);

  /// All positions, ordered by when they opened (then by id).
  final List<Position> positions;

  Iterable<Position> get open => positions.where((p) => p.isOpen);
  Iterable<Position> get closed => positions.where((p) => !p.isOpen);

  Position? positionOfFill(String fillId) {
    for (final p in positions) {
      if (p.fillIds.contains(fillId)) return p;
    }
    return null;
  }

  /// Every close, ordered by time.
  List<Close> get closes => sortedStable(positions.expand((p) => p.closes), PositionMatcher.closeOrder);
}

/// The fills cannot be matched; [fillId] is the first one at fault (null when the problem is the set).
class MatchInvalid extends MatchResult {
  const MatchInvalid(this.fillId, this.reason);
  final String? fillId;
  final String reason;
  @override
  String toString() => 'MatchInvalid($fillId: $reason)';
}

abstract final class PositionMatcher {
  static int order(Fill a, Fill b) {
    final c = a.at.compareTo(b.at);
    return c != 0 ? c : a.seq.compareTo(b.seq);
  }

  /// Execution order remains available after matching, including equal timestamps.
  static int closeOrder(Close a, Close b) {
    final at = a.closedAt.compareTo(b.closedAt);
    if (at != 0) return at;
    final seq = a.closedSeq.compareTo(b.closedSeq);
    return seq != 0 ? seq : a.closeFillId.compareTo(b.closeFillId);
  }

  static int closedPositionOrder(Position a, Position b) => closeOrder(a.closes.last, b.closes.last);

  static MatchResult match(Iterable<Fill> fills) {
    final all = fills.toList();
    final ids = <String>{};
    for (final f in all) {
      final problem = f.problem;
      if (problem != null) return MatchInvalid(f.id, problem);
      if (!ids.add(f.id)) return MatchInvalid(f.id, 'Two fills share the id ${f.id}');
    }
    final positions = <Position>[];
    for (final book in groupByOrdered(all, (Fill f) => f.bookKey).values) {
      final r = _matchBook(book, positions);
      if (r != null) return r;
    }
    positions.sort((a, b) {
      final c = a.openedAt.compareTo(b.openedAt);
      return c != 0 ? c : a.id.compareTo(b.id);
    });
    return MatchOk(List.unmodifiable(positions));
  }

  static MatchInvalid? _matchBook(List<Fill> book, List<Position> out) {
    final slots = <String>{};
    for (final f in book) {
      if (!slots.add('${f.at}/${f.seq}')) {
        return MatchInvalid(f.id, 'Two fills of ${f.contract.label} share the same time');
      }
    }
    Position? current;
    for (final f in sortedStable(book, order)) {
      final expiry = f.contract.expiry;
      if (expiry != null && f.origin == FillOrigin.manual && LocalDate.fromEpochMs(f.at).isAfter(expiry)) {
        return MatchInvalid(f.id, '${f.contract.label} expired on $expiry');
      }
      final fillDirection = f.side == Side.buy ? Direction.long : Direction.short;
      final total = f.valuePaise;
      if (current == null || current.direction == fillDirection) {
        if (f.origin == FillOrigin.expiry) return MatchInvalid(f.id, 'An expiry can only close an open position');
        current ??= _open(f, fillDirection, out);
        current._fillIds.add(f.id);
        current._lots.add(OpenLot(f.id, f.at, f.seq, f.quantity, total, f.charges.total));
        continue;
      }
      // Opposite side: close FIFO, then open the remainder the other way (a flip).
      final open = current.openQuantity;
      final closing = f.quantity > open ? open : f.quantity;
      final opening = InvestmentDecimal.normalise(f.quantity - closing);
      if (opening.signum > 0 && f.origin == FillOrigin.expiry) {
        return MatchInvalid(f.id, 'An expiry cannot close more than is open');
      }
      final closeValue = opening.signum == 0 ? total : InvestmentDecimal.share(total, closing, f.quantity);
      final closeCharges = opening.signum == 0
          ? f.charges.total
          : InvestmentDecimal.share(f.charges.total, closing, f.quantity);
      current._fillIds.add(f.id);
      current._closes.add(
        Close(
          closeFillId: f.id,
          closedAt: f.at,
          closedSeq: f.seq,
          direction: current.direction,
          quantity: closing,
          matched: _consume(current._lots, closing),
          closeValuePaise: closeValue,
          closeChargesPaise: closeCharges,
          origin: f.origin,
          closeKind: _closeKind(f),
        ),
      );
      if (current._lots.isEmpty) {
        current._closedAt = f.at;
        current._closedSeq = f.seq;
        current = null;
      }
      if (opening.signum > 0) {
        current = _open(f, fillDirection, out);
        current._fillIds.add(f.id);
        current._lots.add(OpenLot(f.id, f.at, f.seq, opening, total - closeValue, f.charges.total - closeCharges));
      }
    }
    return null;
  }

  static Position _open(Fill f, Direction d, List<Position> out) {
    final p = Position._(f.id, f.contract, f.product, d, f.at);
    out.add(p);
    return p;
  }

  static List<MatchedLot> _consume(List<OpenLot> lots, ExactDecimal quantity) {
    var need = quantity;
    final parts = <MatchedLot>[];
    while (need.signum > 0) {
      final lot = lots.removeAt(0);
      if (need >= lot.quantity) {
        parts.add(MatchedLot(lot.fillId, lot.at, lot.quantity, lot.valuePaise, lot.chargesPaise));
        need = need - lot.quantity;
      } else {
        final value = InvestmentDecimal.share(lot.valuePaise, need, lot.quantity);
        final charges = InvestmentDecimal.share(lot.chargesPaise, need, lot.quantity);
        parts.add(MatchedLot(lot.fillId, lot.at, InvestmentDecimal.normalise(need), value, charges));
        lots.insert(
          0,
          OpenLot(
            lot.fillId,
            lot.at,
            lot.seq,
            InvestmentDecimal.normalise(lot.quantity - need),
            lot.valuePaise - value,
            lot.chargesPaise - charges,
          ),
        );
        need = ExactDecimal.zero;
      }
    }
    return parts;
  }

  static CloseKind? _closeKind(Fill f) {
    if (f.contract.segment != Segment.options) return null;
    if (f.closeKind != null) return f.closeKind;
    if (f.origin == FillOrigin.expiry) return f.price.signum > 0 ? CloseKind.exercise : CloseKind.expiry;
    return CloseKind.sale;
  }

  /// The fill that settles [position] at expiry at [settlementPrice] (0 for worthless). Closes everything
  /// still open; no charges unless the user adds them (for example STT on an exercised option).
  static Fill expiryFill(
    Position position,
    ExactDecimal settlementPrice, {
    required String id,
    required int at,
    int seq = 0,
    Charges? charges,
  }) {
    if (!position.contract.isDerivative) throw ArgumentError('Only futures and options expire');
    if (!position.isOpen) throw StateError('Position ${position.id} is already closed');
    if (settlementPrice.signum < 0) throw ArgumentError('Settlement price cannot be negative');
    return Fill(
      id: id,
      contract: position.contract,
      product: position.product,
      side: position.direction == Direction.long ? Side.sell : Side.buy,
      at: at,
      seq: seq,
      quantity: position.openQuantity,
      price: settlementPrice,
      charges: charges,
      origin: FillOrigin.expiry,
      closeKind: position.contract.segment == Segment.options
          ? (settlementPrice.signum > 0 ? CloseKind.exercise : CloseKind.expiry)
          : null,
    );
  }
}
