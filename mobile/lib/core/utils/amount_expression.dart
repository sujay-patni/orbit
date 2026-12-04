import 'package:orbit/core/utils/exact_decimal.dart';

/// Shared strict decimal parser; display and money rounding are
/// separate operations. Supports + − × ÷ with precedence; signs on numbers; no parentheses.
ExactDecimal _evaluateDecimal(String expression) {
  final source = expression.trim().replaceAll('−', '-').replaceAll('×', '*').replaceAll('÷', '/');
  if (source.isEmpty) throw const FormatException('empty');
  var position = 0;
  bool isDigit(int i) => i < source.length && source.codeUnitAt(i) >= 0x30 && source.codeUnitAt(i) <= 0x39;
  bool at(String chars) => position < source.length && chars.contains(source[position]);

  ExactDecimal number() {
    final start = position;
    if (at('+-')) position++;
    final digits = position;
    while (isDigit(position)) {
      position++;
    }
    if (position == digits) throw const FormatException('number expected');
    if (at('.')) {
      position++;
      while (isDigit(position)) {
        position++;
      }
    }
    return ExactDecimal.parse(source.substring(start, position));
  }

  ExactDecimal term() {
    var value = number();
    while (at('*/')) {
      final op = source[position++];
      final right = number();
      value = op == '*' ? value * right : value.divideDecimal128(right);
    }
    return value;
  }

  var value = term();
  while (at('+-')) {
    final op = source[position++];
    final right = term();
    value = op == '+' ? value + right : value - right;
  }
  if (position != source.length) throw const FormatException('trailing input');
  return value;
}

T? _orNull<T>(T Function() f) {
  try {
    return f();
  } catch (_) {
    return null;
  }
}

/// Round a final monetary result to minor units; null for malformed input and overflow.
int? evaluateAmount(String expression) =>
    _orNull(() => _evaluateDecimal(expression).movePointRight(2).setScale(0, Rounding.halfUp).toIntExact());

/// The reference calculator continues from its displayed five-decimal result after equals.
String? evaluateCalculator(String expression) => _orNull(() {
  var complete = expression.trim();
  while (complete.isNotEmpty && '+−-×*÷/'.contains(complete[complete.length - 1])) {
    complete = complete.substring(0, complete.length - 1);
  }
  return _evaluateDecimal(complete).setScale(5, Rounding.halfUp).stripTrailingZeros().toPlainString();
});

/// Format minor units as an editable amount without rounding or grouping.
String minorToInput(int minor) {
  final whole = minor ~/ 100;
  final fraction = minor.remainder(100).abs();
  if (fraction == 0) return whole.toString();
  final sign = minor < 0 && whole == 0 ? '-' : '';
  return '$sign$whole.${fraction.toString().padLeft(2, '0')}';
}
