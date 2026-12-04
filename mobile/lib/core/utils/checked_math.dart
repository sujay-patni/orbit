/// Java Math.round(double): nearest long, half ties towards positive infinity, saturated at long limits.
int roundHalfUp(double x) {
  if (x.isNaN) return 0;
  if (x >= 9223372036854775807.toDouble()) return 9223372036854775807;
  if (x <= (-9223372036854775807 - 1).toDouble()) return -9223372036854775807 - 1;
  // Adding 0.5 first incorrectly increments some already-integral doubles at and above 2^52.
  final lower = x.floor();
  return x - lower >= 0.5 ? lower + 1 : lower;
}

/// Math.addExact for 64-bit ints: throws instead of wrapping (Dart ints wrap silently).
int addExact(int a, int b) {
  final r = a + b;
  if ((a >= 0) == (b >= 0) && (r >= 0) != (a >= 0)) throw OverflowError();
  return r;
}

/// Math.subtractExact for 64-bit ints.
int subtractExact(int a, int b) {
  final r = a - b;
  if ((a >= 0) != (b >= 0) && (r >= 0) != (a >= 0)) throw OverflowError();
  return r;
}

class OverflowError implements Exception {
  @override
  String toString() => 'ArithmeticException: long overflow';
}

/// The smallest signed 64-bit integer.
const int64Min = -0x8000000000000000;

/// Truncate toward zero, saturating to the signed 64-bit range. NaN returns zero.
int truncateToInt(double d) {
  if (d.isNaN) return 0;
  if (d >= 9223372036854775807.0) return 0x7fffffffffffffff;
  if (d <= -9223372036854775808.0) return int64Min;
  return d.truncate();
}

/// Truncate toward zero, saturating to the signed 32-bit range. NaN returns zero.
int truncateToInt32(double d) {
  if (d.isNaN) return 0;
  if (d >= 2147483647.0) return 0x7fffffff;
  if (d <= -2147483648.0) return -0x80000000;
  return d.truncate();
}
