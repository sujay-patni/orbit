import 'package:orbit/core/utils/exact_decimal.dart';

/// Investment forms accept amounts with up to two decimal places without rounding.
int? rupeesToPaise(String text) {
  final t = text.trim().replaceAll(',', '');
  if (!RegExp(r'^\d+(\.\d{1,2})?$').hasMatch(t)) return null;
  try {
    return ExactDecimal.parse(t).movePointRight(2).toIntExact();
  } on ArithmeticException {
    return null;
  }
}

int? signedRupeesToPaise(String text) {
  final t = text.trim();
  if (t.startsWith('-') || t.startsWith('−')) {
    final amount = rupeesToPaise(t.substring(1));
    return amount == null ? null : -amount;
  }
  return rupeesToPaise(t);
}

/// Quantities and prices are exact decimals, never double. Money is INR paise (int), like Tx.amount.
/// Canonical strings (no exponent, no trailing zeros) are what gets stored.
abstract final class InvestmentDecimal {
  static const minorDigits = 2;
  static const maxUnitScale = 8;
  static const maxPriceScale = 8;

  static final _plain = RegExp(r'^(\d+(\.\d+)?|\.\d+)$');

  /// Parses a user-entered positive decimal. [wholeOnly] is for stock shares.
  static ParsedDecimal parsePositive(
    String text,
    int maxScale, {
    bool wholeOnly = false,
  }) {
    final clean = text.trim().replaceAll(',', '');
    if (clean.isEmpty) return const ParsedInvalid('Enter a value');
    if (!_plain.hasMatch(clean)) {
      return const ParsedInvalid('Enter a plain number');
    }
    final value = ExactDecimal.parse(clean).stripTrailingZeros();
    if (value.signum <= 0) return const ParsedInvalid('Must be more than zero');
    final scale = value.scale < 0 ? 0 : value.scale;
    if (wholeOnly && scale > 0) {
      return const ParsedInvalid('Shares must be whole numbers');
    }
    if (scale > maxScale) {
      return ParsedInvalid('Use at most $maxScale decimal places');
    }
    return ParsedOk(normalise(value));
  }

  static ParsedDecimal parseQuantity(String text, {required bool wholeOnly}) =>
      parsePositive(text, wholeOnly ? 0 : maxUnitScale, wholeOnly: wholeOnly);

  static ParsedDecimal parsePrice(String text) => parsePositive(text, maxPriceScale);

  /// Strips trailing zeros and keeps scale ≥ 0, so equal values compare and store equally.
  static ExactDecimal normalise(ExactDecimal value) {
    final s = value.stripTrailingZeros();
    return s.scale < 0 ? s.setScale(0) : s;
  }

  static String canonical(ExactDecimal value) => normalise(value).toPlainString();

  /// quantity × price (rupees) → paise, rounded half-up. Throws ArithmeticException on overflow.
  static int grossPaise(ExactDecimal quantity, ExactDecimal price) =>
      (quantity * price).movePointRight(minorDigits).setScale(0, Rounding.halfUp).toIntExact();

  /// Proportional share of [totalPaise] for [part] of [whole], rounded half-up.
  static int share(int totalPaise, ExactDecimal part, ExactDecimal whole) =>
      (ExactDecimal.fromInt(totalPaise) * part).divideToScale(whole, 0, Rounding.halfUp).toIntExact();
}

sealed class ParsedDecimal {
  const ParsedDecimal();
}

class ParsedOk extends ParsedDecimal {
  const ParsedOk(this.value);
  final ExactDecimal value;
}

class ParsedInvalid extends ParsedDecimal {
  const ParsedInvalid(this.reason);
  final String reason;
}
