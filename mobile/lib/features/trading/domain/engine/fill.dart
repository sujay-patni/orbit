import 'package:orbit/core/utils/checked_math.dart';
import 'package:orbit/core/utils/exact_decimal.dart';
import 'package:orbit/features/investments/investments.dart' show InvestmentDecimal;
import 'package:orbit/features/trading/domain/engine/contract.dart';

/// INTRADAY: opened and meant to be closed the same day. CARRY: held overnight (F&O carried forward; for
/// equity this is delivery, which real trading refuses and only paper uses).
enum Product { intraday, carry }

enum Side { buy, sell }

/// The segments a review and the charge table split by (PLAN §1): equity intraday, equity delivery
/// (paper only), futures, options.
enum TradeKind { intraday, delivery, futures, options }

TradeKind tradeKindOf(Contract contract, Product product) => switch (contract.segment) {
  Segment.equity => product == Product.intraday ? TradeKind.intraday : TradeKind.delivery,
  Segment.futures => TradeKind.futures,
  Segment.options => TradeKind.options,
};

/// MANUAL: typed by the user. EXPIRY: created by the Expire action at the settlement price.
enum FillOrigin { manual, expiry }

/// How an options position was closed (F8 needs it for tax). Null for equity and futures.
enum CloseKind { sale, exercise, expiry }

/// The charge parts of a contract note (PLAN D3). All INR paise, never negative.
enum ChargePart { brokerage, stt, exchange, sebi, stamp, gst, other }

/// Charges of one fill: a [total], optionally split into [parts]. When parts are given they must add up to
/// the total exactly.
class Charges {
  Charges(this.total, [Map<ChargePart, int> parts = const {}]) : parts = Map.unmodifiable(parts) {
    if (total < 0) throw ArgumentError('Charges cannot be negative');
    if (this.parts.values.any((v) => v < 0)) {
      throw ArgumentError('A charge part cannot be negative');
    }
    if (this.parts.isNotEmpty && this.parts.values.fold(0, addExact) != total) {
      throw ArgumentError('Charge parts must add up to the total');
    }
  }

  factory Charges.ofParts(Map<ChargePart, int> parts) => Charges(parts.values.fold(0, addExact), parts);

  static final none = Charges(0);

  final int total;
  final Map<ChargePart, int> parts;

  bool get isSplit => parts.isNotEmpty;

  @override
  bool operator ==(Object other) {
    if (other is! Charges || other.total != total || other.parts.length != parts.length) {
      return false;
    }
    return parts.entries.every((e) => other.parts[e.key] == e.value);
  }

  @override
  int get hashCode => Object.hash(
    total,
    Object.hashAllUnordered(
      parts.entries.map((e) => Object.hash(e.key, e.value)),
    ),
  );

  @override
  String toString() => 'Charges($total${isSplit ? ' $parts' : ''})';
}

/// One executed order (or an expiry settlement). [quantity] is in units (lots × lot size for F&O), whole and
/// positive. [price] is in rupees per unit and may be zero only for an expiry fill. [at] is epoch ms; [seq]
/// orders fills with the same time.
class Fill {
  Fill({
    required this.id,
    required this.contract,
    required this.product,
    required this.side,
    required this.at,
    this.seq = 0,
    required ExactDecimal quantity,
    required ExactDecimal price,
    Charges? charges,
    this.origin = FillOrigin.manual,
    this.closeKind,
  }) : quantity = InvestmentDecimal.normalise(quantity),
       price = InvestmentDecimal.normalise(price),
       charges = charges ?? Charges.none;

  final String id;
  final Contract contract;
  final Product product;
  final Side side;
  final int at, seq;
  final ExactDecimal quantity, price;
  final Charges charges;
  final FillOrigin origin;
  final CloseKind? closeKind;

  /// quantity × price in paise, rounded half-up (as Investments does).
  int get valuePaise => InvestmentDecimal.grossPaise(quantity, price);

  TradeKind get kind => tradeKindOf(contract, product);

  /// Matching group: fills of one contract and product form one book.
  String get bookKey => '${contract.key}|${product.name}';

  Fill copyWith({
    String? id,
    int? at,
    int? seq,
    ExactDecimal? quantity,
    ExactDecimal? price,
    Charges? charges,
  }) => Fill(
    id: id ?? this.id,
    contract: contract,
    product: product,
    side: side,
    at: at ?? this.at,
    seq: seq ?? this.seq,
    quantity: quantity ?? this.quantity,
    price: price ?? this.price,
    charges: charges ?? this.charges,
    origin: origin,
    closeKind: closeKind,
  );

  /// Why this fill cannot be matched, or null. Shape only; position rules are the matcher's.
  String? get problem {
    if (id.isEmpty) return 'A fill has no id';
    if (quantity.signum <= 0) return 'Quantity must be more than zero';
    if (quantity.scale > 0) return 'Quantity must be a whole number of units';
    if (price.signum < 0) return 'Price cannot be negative';
    if (price.signum == 0 && origin != FillOrigin.expiry) {
      return 'Price must be more than zero';
    }
    if (origin == FillOrigin.expiry && !contract.isDerivative) {
      return 'Only futures and options expire';
    }
    if (closeKind != null && contract.segment != Segment.options) {
      return 'Only options record how they closed';
    }
    try {
      valuePaise;
    } on ArithmeticException {
      return 'The trade value is too large';
    }
    return null;
  }

  @override
  String toString() => 'Fill($id ${side.name} $quantity ${contract.key} @ $price)';
}
