import 'package:orbit/core/utils/dates.dart';
import 'package:orbit/core/utils/exact_decimal.dart';
import 'package:orbit/features/investments/investments.dart' show InvestmentDecimal;

/// What can be traded (PLAN D5). Shared by real trading and paper; pure Dart.
enum Segment { equity, futures, options }

enum OptionType { ce, pe }

enum Exchange { nse, bse }

/// One tradable instrument. Equity: [symbol] only. Futures: [symbol] is the underlying, plus [expiry] and
/// [lotSize]. Options: as futures plus [strike] and [optionType].
///
/// [lotSize] is informational (the form converts lots to units); quantities in fills are always units, so a
/// later lot-size change never changes an old trade. It is not part of [key].
class Contract {
  Contract._(this.segment, this.exchange, this.symbol, this.expiry, this.strike, this.optionType, this.lotSize);

  factory Contract.equity(String symbol, {Exchange exchange = Exchange.nse}) =>
      Contract._(Segment.equity, exchange, _symbol(symbol), null, null, null, null);

  factory Contract.future(
    String underlying,
    LocalDate expiry, {
    required int lotSize,
    Exchange exchange = Exchange.nse,
  }) => Contract._(Segment.futures, exchange, _symbol(underlying), expiry, null, null, _lot(lotSize));

  factory Contract.option(
    String underlying,
    LocalDate expiry,
    ExactDecimal strike,
    OptionType type, {
    required int lotSize,
    Exchange exchange = Exchange.nse,
  }) {
    if (strike.signum <= 0) throw ArgumentError('Strike must be more than zero');
    return Contract._(
      Segment.options,
      exchange,
      _symbol(underlying),
      expiry,
      InvestmentDecimal.normalise(strike),
      type,
      _lot(lotSize),
    );
  }

  final Segment segment;
  final Exchange exchange;
  final String symbol;
  final LocalDate? expiry;
  final ExactDecimal? strike;
  final OptionType? optionType;
  final int? lotSize;

  bool get isDerivative => segment != Segment.equity;

  /// Stable identity, used to group fills. Examples: `EQ:NSE:RELIANCE`, `FUT:NSE:NIFTY:2026-11-25`,
  /// `OPT:NSE:NIFTY:2026-11-25:25000:CE`.
  String get key => switch (segment) {
    Segment.equity => 'EQ:${exchange.name.toUpperCase()}:$symbol',
    Segment.futures => 'FUT:${exchange.name.toUpperCase()}:$symbol:$expiry',
    Segment.options =>
      'OPT:${exchange.name.toUpperCase()}:$symbol:$expiry:${strike!.toPlainString()}:${optionType!.name.toUpperCase()}',
  };

  /// Short label for lists, e.g. `NIFTY 25 Nov 25000 CE`.
  String get label => switch (segment) {
    Segment.equity => symbol,
    Segment.futures => '$symbol ${_short(expiry!)} FUT',
    Segment.options => '$symbol ${_short(expiry!)} ${strike!.toPlainString()} ${optionType!.name.toUpperCase()}',
  };

  @override
  bool operator ==(Object other) => other is Contract && other.key == key && other.lotSize == lotSize;

  @override
  int get hashCode => Object.hash(key, lotSize);

  @override
  String toString() => key;

  static String _symbol(String s) {
    final t = s.trim().toUpperCase();
    if (!RegExp(r'^[A-Z0-9][A-Z0-9&_.-]{0,29}$').hasMatch(t)) throw ArgumentError('Invalid symbol "$s"');
    return t;
  }

  static int _lot(int v) {
    if (v <= 0) throw ArgumentError('Lot size must be more than zero');
    return v;
  }

  static const _months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
  static String _short(LocalDate d) => '${d.day} ${_months[d.month - 1]}';
}
