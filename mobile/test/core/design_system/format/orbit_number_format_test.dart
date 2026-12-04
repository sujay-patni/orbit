import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/core/design_system/format/orbit_number_format.dart';

void main() {
  const thousands = OrbitNumberFormat(grouping: OrbitDigitGrouping.thousands);
  const indian = OrbitNumberFormat(grouping: OrbitDigitGrouping.indian);

  test('saved minor units keep two decimals, sign, and configured grouping', () {
    expect(thousands.formatMinor(123456789), '1,234,567.89');
    expect(indian.formatMinor(-123456789), '−12,34,567.89');
    expect(indian.formatMinor(-1), '−0.01');
    expect(thousands.formatMinor(9007199254740993), '90,071,992,547,409.93');
  });

  test('each live operand groups while unfinished syntax remains visible', () {
    const expression = '−1234567.5+2000.×30÷';
    expect(thousands.formatExpression(expression), '−1,234,567.5+2,000.×30÷');
    expect(indian.formatExpression(expression), '−12,34,567.5+2,000.×30÷');
    expect(indian.formatExpression(''), '');
  });

  test('custom separators only affect display', () {
    const format = OrbitNumberFormat(
      grouping: OrbitDigitGrouping.thousands,
      decimalSeparator: ',',
      groupSeparator: ' ',
    );
    expect(format.formatMinor(100005), '1 000,05');
    expect(format.formatExpression('1000.05+1000.'), '1 000,05+1 000,');
  });
}
