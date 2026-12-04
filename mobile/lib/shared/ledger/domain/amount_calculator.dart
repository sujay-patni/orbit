import 'package:orbit/core/utils/exact_decimal.dart';

export 'package:orbit/core/utils/amount_expression.dart' show evaluateAmount, evaluateCalculator;

/// Currency rates are values in the main currency. Decimal HALF_UP rounding for both signs.
int convertMinor(int minor, double fromRate, double toRate) {
  if (!(fromRate.isFinite && fromRate > 0 && toRate.isFinite && toRate > 0)) {
    throw ArgumentError('Invalid rate');
  }
  return (ExactDecimal.fromInt(minor) * ExactDecimal.fromDouble(fromRate))
      .divideToScale(ExactDecimal.fromDouble(toRate), 0, Rounding.halfUp)
      .toIntExact();
}
