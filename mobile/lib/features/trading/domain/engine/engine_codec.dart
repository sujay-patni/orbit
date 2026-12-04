import 'package:orbit/core/utils/dates.dart';
import 'package:orbit/core/utils/exact_decimal.dart';
import 'package:orbit/features/investments/investments.dart' show InvestmentDecimal;
import 'package:orbit/features/trading/domain/engine/contract.dart';
import 'package:orbit/features/trading/domain/engine/fill.dart';

/// Strict JSON for the engine types, shared by `trading_records` and `paper_records` rows. Unknown or missing
/// fields, wrong types and non-canonical decimals are refused with [FormatException]; nothing is guessed.
abstract final class EngineCodec {
  static Map<String, Object?> contract(Contract c) => {
    'segment': c.segment.name,
    'exchange': c.exchange.name,
    'symbol': c.symbol,
    if (c.expiry != null) 'expiry': c.expiry.toString(),
    if (c.strike != null) 'strike': c.strike!.toPlainString(),
    if (c.optionType != null) 'optionType': c.optionType!.name,
    if (c.lotSize != null) 'lotSize': c.lotSize,
  };

  static Contract contractFrom(Object? raw) {
    final m = _map(raw, 'contract');
    final segment = enumOf(Segment.values, m['segment'], 'segment');
    final exchange = enumOf(Exchange.values, m['exchange'], 'exchange');
    final symbol = str(m['symbol'], 'symbol');
    final allowed = switch (segment) {
      Segment.equity => {'segment', 'exchange', 'symbol'},
      Segment.futures => {'segment', 'exchange', 'symbol', 'expiry', 'lotSize'},
      Segment.options => {'segment', 'exchange', 'symbol', 'expiry', 'strike', 'optionType', 'lotSize'},
    };
    exactKeys(m, allowed, 'contract');
    try {
      final c = switch (segment) {
        Segment.equity => Contract.equity(symbol, exchange: exchange),
        Segment.futures => Contract.future(
          symbol,
          date(m['expiry'], 'expiry'),
          lotSize: integer(m['lotSize'], 'lotSize'),
          exchange: exchange,
        ),
        Segment.options => Contract.option(
          symbol,
          date(m['expiry'], 'expiry'),
          decimal(m['strike'], 'strike'),
          enumOf(OptionType.values, m['optionType'], 'optionType'),
          lotSize: integer(m['lotSize'], 'lotSize'),
          exchange: exchange,
        ),
      };
      if (c.symbol != symbol) throw const FormatException('Symbol is not canonical');
      return c;
    } on ArgumentError catch (e) {
      throw FormatException('Invalid contract: ${e.message}');
    }
  }

  static Map<String, Object?> charges(Charges c) => {
    'total': c.total,
    if (c.isSplit) 'parts': {for (final e in c.parts.entries) e.key.name: e.value},
  };

  static Charges chargesFrom(Object? raw) {
    final m = _map(raw, 'charges');
    exactKeys(m, {'total', 'parts'}, 'charges', required: {'total'});
    final total = integer(m['total'], 'charges total');
    final parts = <ChargePart, int>{};
    if (m.containsKey('parts')) {
      final p = _map(m['parts'], 'charge parts');
      if (p.isEmpty) throw const FormatException('Empty charge parts');
      for (final e in p.entries) {
        parts[enumOf(ChargePart.values, e.key, 'charge part')] = integer(e.value, 'charge part');
      }
    }
    try {
      return Charges(total, parts);
    } on ArgumentError catch (e) {
      throw FormatException('Invalid charges: ${e.message}');
    }
  }

  /// A fill without its id (the id is the record's).
  static Map<String, Object?> fill(Fill f) => {
    'contract': contract(f.contract),
    'product': f.product.name,
    'side': f.side.name,
    'at': f.at,
    'seq': f.seq,
    'quantity': InvestmentDecimal.canonical(f.quantity),
    'price': InvestmentDecimal.canonical(f.price),
    'charges': charges(f.charges),
    'origin': f.origin.name,
    if (f.closeKind != null) 'closeKind': f.closeKind!.name,
  };

  static const fillKeys = {
    'contract',
    'product',
    'side',
    'at',
    'seq',
    'quantity',
    'price',
    'charges',
    'origin',
    'closeKind',
  };

  /// Reads the fill fields of [m] (which may hold other fields too; the caller checks the full key set).
  static Fill fillFrom(String id, Map<String, Object?> m) {
    for (final k in fillKeys) {
      if (k != 'closeKind' && !m.containsKey(k)) throw FormatException('Missing $k');
    }
    final f = Fill(
      id: id,
      contract: contractFrom(m['contract']),
      product: enumOf(Product.values, m['product'], 'product'),
      side: enumOf(Side.values, m['side'], 'side'),
      at: integer(m['at'], 'at'),
      seq: integer(m['seq'], 'seq'),
      quantity: decimal(m['quantity'], 'quantity'),
      price: decimal(m['price'], 'price', allowZero: true),
      charges: chargesFrom(m['charges']),
      origin: enumOf(FillOrigin.values, m['origin'], 'origin'),
      closeKind: m.containsKey('closeKind') ? enumOf(CloseKind.values, m['closeKind'], 'closeKind') : null,
    );
    final problem = f.problem;
    if (problem != null) throw FormatException(problem);
    return f;
  }

  // Strict readers, shared by the record codecs.

  static Map<String, Object?> _map(Object? raw, String what) {
    if (raw is! Map) throw FormatException('Invalid $what');
    if (raw.keys.any((k) => k is! String)) throw FormatException('Invalid $what');
    return raw.cast<String, Object?>();
  }

  static Map<String, Object?> map(Object? raw, String what) => _map(raw, what);

  static void exactKeys(Map<String, Object?> m, Set<String> allowed, String what, {Set<String>? required}) {
    final extra = m.keys.where((k) => !allowed.contains(k));
    if (extra.isNotEmpty) throw FormatException('Unknown field ${extra.first} in $what');
    for (final k in required ?? allowed) {
      if (!m.containsKey(k)) throw FormatException('Missing $k in $what');
    }
  }

  static String str(Object? v, String what, {bool allowEmpty = false, int maxLength = 200}) {
    if (v is! String || (!allowEmpty && v.trim().isEmpty) || v.length > maxLength) {
      throw FormatException('Invalid $what');
    }
    return v;
  }

  static int integer(Object? v, String what) {
    if (v is! int) throw FormatException('Invalid $what');
    return v;
  }

  static bool boolean(Object? v, String what) {
    if (v is! bool) throw FormatException('Invalid $what');
    return v;
  }

  static T enumOf<T extends Enum>(List<T> values, Object? v, String what) {
    for (final e in values) {
      if (e.name == v) return e;
    }
    throw FormatException('Invalid $what');
  }

  static LocalDate date(Object? v, String what) {
    if (v is! String) throw FormatException('Invalid $what');
    final d = LocalDate.parse(v);
    if (d.toString() != v) throw FormatException('Invalid $what');
    return d;
  }

  /// A canonical positive decimal string (no exponent, no trailing zeros).
  static ExactDecimal decimal(Object? v, String what, {bool allowZero = false}) {
    if (v is! String || !RegExp(r'^\d+(\.\d+)?$').hasMatch(v)) throw FormatException('Invalid $what');
    final d = ExactDecimal.parse(v);
    if (InvestmentDecimal.canonical(d) != v) throw FormatException('Invalid $what');
    if (d.signum == 0 && !allowZero) throw FormatException('Invalid $what');
    return d;
  }
}
