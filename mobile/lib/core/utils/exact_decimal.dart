/// Exact decimal arithmetic with java.math.BigDecimal's semantics, so Dart computes the same paisa
/// as the original ledger format. Value = unscaled × 10^-scale. Only the operations Orbit uses are provided.
library;

enum Rounding { up, down, ceiling, floor, halfUp, halfDown, halfEven, unnecessary }

class ExactDecimal implements Comparable<ExactDecimal> {
  ExactDecimal._(this.unscaled, this.scale);

  final BigInt unscaled;
  final int scale;

  static final zero = ExactDecimal._(BigInt.zero, 0);
  static final one = ExactDecimal._(BigInt.one, 0);

  /// BigDecimal.valueOf(long).
  factory ExactDecimal.fromInt(int v) => ExactDecimal._(BigInt.from(v), 0);

  factory ExactDecimal.of(BigInt unscaled, int scale) => ExactDecimal._(unscaled, scale);

  /// BigDecimal.valueOf(double): the decimal of the double's shortest string form.
  factory ExactDecimal.fromDouble(double d) {
    if (!d.isFinite) throw ArgumentError('Infinite or NaN');
    return ExactDecimal.parse(d.toString());
  }

  /// new BigDecimal(String): optional sign, digits with an optional point, optional exponent.
  /// Throws FormatException on anything else (same inputs Java rejects).
  factory ExactDecimal.parse(String s) {
    final m = _pattern.firstMatch(s);
    if (m == null) throw FormatException('Not a decimal', s);
    final intPart = m.group(2) ?? '';
    final fracPart = m.group(3) ?? '';
    if (intPart.isEmpty && fracPart.isEmpty) throw FormatException('Not a decimal', s);
    final exp = m.group(4) == null ? 0 : int.parse(m.group(4)!.replaceFirst('+', ''));
    var u = BigInt.parse('$intPart$fracPart');
    if (m.group(1) == '-') u = -u;
    return ExactDecimal._(u, fracPart.length - exp);
  }

  static ExactDecimal? tryParse(String s) {
    try {
      return ExactDecimal.parse(s);
    } on FormatException {
      return null;
    }
  }

  static final _pattern = RegExp(r'^([+-]?)(\d*)(?:\.(\d*))?(?:[eE]([+-]?\d+))?$');

  int get signum => unscaled.sign;
  bool get isZero => unscaled == BigInt.zero;

  /// Number of significant digits (BigDecimal.precision()).
  int get precision => unscaled == BigInt.zero ? 1 : unscaled.abs().toString().length;

  ExactDecimal operator -() => ExactDecimal._(-unscaled, scale);
  ExactDecimal abs() => signum < 0 ? -this : this;

  ExactDecimal operator +(ExactDecimal o) {
    final s = scale > o.scale ? scale : o.scale;
    return ExactDecimal._(_rescaleUp(s) + o._rescaleUp(s), s);
  }

  ExactDecimal operator -(ExactDecimal o) => this + (-o);
  ExactDecimal operator *(ExactDecimal o) => ExactDecimal._(unscaled * o.unscaled, scale + o.scale);

  /// divide(divisor, scale, roundingMode).
  ExactDecimal divideToScale(ExactDecimal o, int newScale, Rounding mode) {
    if (o.isZero) throw ArgumentError('Division by zero');
    // q = (u1 × 10^-s1) / (u2 × 10^-s2) × 10^newScale = u1 × 10^(newScale - s1 + s2) / u2
    final shift = newScale - scale + o.scale;
    var num = unscaled;
    var den = o.unscaled;
    if (shift >= 0) {
      num *= _pow10(shift);
    } else {
      den *= _pow10(-shift);
    }
    return ExactDecimal._(_divRound(num, den, mode), newScale);
  }

  /// divide(divisor, MathContext.DECIMAL128): 34 significant digits, HALF_EVEN. Orbit only uses the
  /// value (every result is later rounded to a fixed scale), so the result is returned normalised.
  ExactDecimal divideDecimal128(ExactDecimal o) {
    if (o.isZero) throw ArgumentError('Division by zero');
    if (isZero) return zero;
    // A scale that gives the truncated quotient at least 35 significant digits.
    final s = 36 - ((precision - scale) - (o.precision - o.scale));
    final shift = s - scale + o.scale;
    var num = unscaled.abs();
    var den = o.unscaled.abs();
    if (shift >= 0) {
      num *= _pow10(shift);
    } else {
      den *= _pow10(-shift);
    }
    final exact = num.remainder(den) == BigInt.zero;
    final truncated = ExactDecimal._(num ~/ den, s);
    if (exact && truncated._stripped().precision <= 34) {
      final v = truncated._stripped();
      return signum * o.signum < 0 ? -v : v;
    }
    return divideToScale(o, s - (truncated.precision - 34), Rounding.halfEven)._stripped();
  }

  /// setScale(newScale, roundingMode).
  ExactDecimal setScale(int newScale, [Rounding mode = Rounding.unnecessary]) {
    if (newScale >= scale) return ExactDecimal._(_rescaleUp(newScale), newScale);
    return ExactDecimal._(_divRound(unscaled, _pow10(scale - newScale), mode), newScale);
  }

  /// movePointRight(n): scale - n, never below zero.
  ExactDecimal movePointRight(int n) {
    final s = scale - n;
    return s >= 0 ? ExactDecimal._(unscaled, s) : ExactDecimal._(unscaled * _pow10(-s), 0);
  }

  /// movePointLeft(n).
  ExactDecimal movePointLeft(int n) {
    final s = scale + n;
    return s >= 0 ? ExactDecimal._(unscaled, s) : ExactDecimal._(unscaled * _pow10(-s), 0);
  }

  /// stripTrailingZeros(): zero becomes 0 (scale 0), as in Java 8+.
  ExactDecimal stripTrailingZeros() => _stripped();

  ExactDecimal _stripped() {
    if (isZero) return zero;
    var u = unscaled;
    var s = scale;
    final ten = BigInt.from(10);
    while (u.remainder(ten) == BigInt.zero) {
      u ~/= ten;
      s--;
    }
    return ExactDecimal._(u, s);
  }

  /// toPlainString(): no exponent.
  String toPlainString() {
    if (scale <= 0) return (unscaled * _pow10(-scale)).toString();
    final neg = unscaled.isNegative;
    var digits = unscaled.abs().toString();
    if (digits.length <= scale) digits = '0' * (scale - digits.length + 1) + digits;
    final point = digits.length - scale;
    return '${neg ? '-' : ''}${digits.substring(0, point)}.${digits.substring(point)}';
  }

  /// longValueExact(): throws when there is a fraction or it doesn't fit in 64 bits.
  int toIntExact() {
    final s = stripTrailingZeros();
    if (s.scale > 0) throw ArithmeticException('Rounding necessary');
    final v = s.unscaled * _pow10(-s.scale);
    if (v > _maxLong || v < _minLong) throw ArithmeticException('Overflow');
    return v.toInt();
  }

  BigInt toBigIntExact() {
    final s = stripTrailingZeros();
    if (s.scale > 0) throw ArithmeticException('Rounding necessary');
    return s.unscaled * _pow10(-s.scale);
  }

  double toDouble() => double.parse(toPlainString());

  @override
  int compareTo(ExactDecimal o) {
    final s = scale > o.scale ? scale : o.scale;
    return _rescaleUp(s).compareTo(o._rescaleUp(s));
  }

  bool operator <(ExactDecimal o) => compareTo(o) < 0;
  bool operator <=(ExactDecimal o) => compareTo(o) <= 0;
  bool operator >(ExactDecimal o) => compareTo(o) > 0;
  bool operator >=(ExactDecimal o) => compareTo(o) >= 0;

  /// Java equals(): same value AND same scale. Use compareTo for value equality.
  @override
  bool operator ==(Object other) => other is ExactDecimal && other.unscaled == unscaled && other.scale == scale;
  @override
  int get hashCode => Object.hash(unscaled, scale);

  /// BigDecimal.toString() for plain-range numbers (debugging only).
  @override
  String toString() => toPlainString();

  BigInt _rescaleUp(int s) => unscaled * _pow10(s - scale);

  static final _maxLong = BigInt.parse('9223372036854775807');
  static final _minLong = BigInt.parse('-9223372036854775808');
  static final _pow10Cache = <int, BigInt>{};
  static BigInt _pow10(int n) => _pow10Cache.putIfAbsent(n, () => BigInt.from(10).pow(n));

  /// num / den rounded with [mode]; Rounding.unnecessary throws when the result is inexact.
  static BigInt _divRound(BigInt num, BigInt den, Rounding mode) {
    if (den.isNegative) {
      num = -num;
      den = -den;
    }
    final q = num ~/ den; // truncates toward zero
    final rem = num - q * den;
    if (rem == BigInt.zero) return q;
    final positive = num.isNegative == false;
    final away = positive ? q + BigInt.one : q - BigInt.one;
    final twice = rem.abs() * BigInt.two;
    final cmpHalf = twice.compareTo(den);
    switch (mode) {
      case Rounding.unnecessary:
        throw ArithmeticException('Rounding necessary');
      case Rounding.down:
        return q;
      case Rounding.up:
        return away;
      case Rounding.ceiling:
        return positive ? away : q;
      case Rounding.floor:
        return positive ? q : away;
      case Rounding.halfUp:
        return cmpHalf >= 0 ? away : q;
      case Rounding.halfDown:
        return cmpHalf > 0 ? away : q;
      case Rounding.halfEven:
        if (cmpHalf != 0) return cmpHalf > 0 ? away : q;
        return q.isEven ? q : away;
    }
  }
}

class ArithmeticException implements Exception {
  ArithmeticException(this.message);
  final String message;
  @override
  String toString() => 'ArithmeticException: $message';
}
