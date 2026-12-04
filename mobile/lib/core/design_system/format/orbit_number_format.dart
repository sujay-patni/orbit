import 'package:flutter/widgets.dart';
import 'package:orbit/core/utils/currency_grouping.dart';

enum OrbitDigitGrouping { thousands, indian }

/// Displays money and in-progress expressions while their raw values stay ungrouped.
@immutable
class OrbitNumberFormat {
  const OrbitNumberFormat({
    required this.grouping,
    this.decimalSeparator = '.',
    this.groupSeparator = ',',
  });

  final OrbitDigitGrouping grouping;
  final String decimalSeparator;
  final String groupSeparator;

  /// The automatic choice: lakh grouping for currencies that use it, thousands otherwise.
  static OrbitDigitGrouping defaultGroupingFor(String currency) =>
      usesLakhGrouping(currency) ? OrbitDigitGrouping.indian : OrbitDigitGrouping.thousands;

  /// F8's `Settings.digitGrouping` for [currency]: 'thousands', 'indian', or anything else = automatic.
  static OrbitDigitGrouping resolveGrouping(String setting, String currency) => switch (setting) {
    'thousands' => OrbitDigitGrouping.thousands,
    'indian' => OrbitDigitGrouping.indian,
    _ => defaultGroupingFor(currency),
  };

  @override
  bool operator ==(Object other) =>
      other is OrbitNumberFormat &&
      other.grouping == grouping &&
      other.decimalSeparator == decimalSeparator &&
      other.groupSeparator == groupSeparator;

  @override
  int get hashCode => Object.hash(grouping, decimalSeparator, groupSeparator);

  static final _operands = RegExp(r'[0-9]+(?:\.[0-9]*)?');

  String formatMinor(int minor) {
    final sign = minor < 0 ? '−' : '';
    final whole = (minor ~/ 100).abs();
    final fraction = minor.remainder(100).abs().toString().padLeft(2, '0');
    return '$sign${_groupDigits(whole.toString())}$decimalSeparator$fraction';
  }

  /// Applies grouping to each operand, including an unfinished trailing decimal.
  String formatExpression(String expression) => expression.replaceAllMapped(_operands, (match) {
    final operand = match[0]!;
    final decimal = operand.indexOf('.');
    if (decimal < 0) return _groupDigits(operand);
    return '${_groupDigits(operand.substring(0, decimal))}$decimalSeparator${operand.substring(decimal + 1)}';
  });

  String _groupDigits(String digits) {
    final suffix = digits.length - 3;
    if (suffix <= 0) return digits;
    final width = grouping == OrbitDigitGrouping.indian ? 2 : 3;
    final first = (suffix - 1) % width + 1;
    final parts = [digits.substring(0, first)];
    for (var start = first; start < suffix; start += width) {
      parts.add(digits.substring(start, start + width));
    }
    parts.add(digits.substring(suffix));
    return parts.join(groupSeparator);
  }
}
