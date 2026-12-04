import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/core/utils/exact_decimal.dart';

// Characterisation of the exact decimal type (R0): pins today's results so the type can be renamed and moved
// without any change in behaviour.
ExactDecimal d(String s) => ExactDecimal.parse(s);

void main() {
  group('parsing', () {
    test('accepts sign, fraction and exponent and keeps the written scale', () {
      expect(d('12.50').scale, 2);
      expect(d('12.50').unscaled, BigInt.from(1250));
      expect(d('-0.5').toPlainString(), '-0.5');
      expect(d('+7').toPlainString(), '7');
      expect(d('.5').toPlainString(), '0.5');
      expect(d('5.').scale, 0);
      expect(d('1.5e3').toPlainString(), '1500');
      expect(d('1.5E-3').toPlainString(), '0.0015');
      expect(d('1e+2').scale, -2);
    });
    test('rejects malformed text', () {
      for (final bad in ['', '.', '-', 'abc', '1,000', ' 1', '1 ', '1e', '0x10', '1.2.3']) {
        expect(() => d(bad), throwsFormatException, reason: bad);
        expect(ExactDecimal.tryParse(bad), isNull, reason: bad);
      }
    });
    test('fromDouble uses the shortest string form and rejects non-finite values', () {
      expect(ExactDecimal.fromDouble(0.1).toPlainString(), '0.1');
      expect(ExactDecimal.fromDouble(100.0).toPlainString(), '100.0');
      expect(() => ExactDecimal.fromDouble(double.nan), throwsArgumentError);
      expect(() => ExactDecimal.fromDouble(double.infinity), throwsArgumentError);
    });
    test('fromInt and constants', () {
      expect(ExactDecimal.fromInt(-42).toPlainString(), '-42');
      expect(ExactDecimal.zero.isZero, isTrue);
      expect(ExactDecimal.one.toPlainString(), '1');
      expect(ExactDecimal.of(BigInt.from(12345), 3).toPlainString(), '12.345');
    });
  });

  group('arithmetic', () {
    test('add, subtract and multiply are exact and combine scales', () {
      expect((d('1.10') + d('2.205')).toPlainString(), '3.305');
      expect((d('1.10') - d('2.205')).toPlainString(), '-1.105');
      expect((d('1.5') * d('-0.25')).toPlainString(), '-0.375');
      expect((d('1.5') * d('-0.25')).scale, 3);
      expect((-d('3.0')).toPlainString(), '-3.0');
      expect(d('-3.0').abs().toPlainString(), '3.0');
    });
    test('signum, precision and isZero', () {
      expect(d('-0.01').signum, -1);
      expect(d('0.00').signum, 0);
      expect(d('0.00').isZero, isTrue);
      expect(d('123.45').precision, 5);
      expect(d('0').precision, 1);
    });
  });

  group('rounding to a scale', () {
    final modes = Rounding.values.where((m) => m != Rounding.unnecessary);
    // value -> expected per mode in enum order: up, down, ceiling, floor, halfUp, halfDown, halfEven
    final table = <String, List<String>>{
      '2.5': ['3', '2', '3', '2', '3', '2', '2'],
      '3.5': ['4', '3', '4', '3', '4', '3', '4'],
      '-2.5': ['-3', '-2', '-2', '-3', '-3', '-2', '-2'],
      '2.51': ['3', '2', '3', '2', '3', '3', '3'],
      '-2.49': ['-3', '-2', '-2', '-3', '-2', '-2', '-2'],
      '7': ['7', '7', '7', '7', '7', '7', '7'],
    };
    for (final e in table.entries) {
      test('setScale(0) of ${e.key} in every rounding mode', () {
        expect([for (final m in modes) d(e.key).setScale(0, m).toPlainString()], e.value);
      });
    }
    test('unnecessary rounding throws only when inexact; scaling up pads zeros', () {
      expect(d('2.50').setScale(1).toPlainString(), '2.5');
      expect(() => d('2.55').setScale(1), throwsA(isA<ArithmeticException>()));
      expect(d('2.5').setScale(3).toPlainString(), '2.500');
      expect(ArithmeticException('x').toString(), 'ArithmeticException: x');
    });
  });

  group('division', () {
    test('divideToScale rounds with the given mode and rejects zero', () {
      expect(d('10').divideToScale(d('3'), 2, Rounding.halfUp).toPlainString(), '3.33');
      expect(d('-10').divideToScale(d('3'), 2, Rounding.floor).toPlainString(), '-3.34');
      expect(d('1').divideToScale(d('8'), 2, Rounding.halfEven).toPlainString(), '0.12');
      expect(d('1').divideToScale(d('-8'), 2, Rounding.halfUp).toPlainString(), '-0.13');
      expect(() => d('1').divideToScale(ExactDecimal.zero, 2, Rounding.halfUp), throwsArgumentError);
    });
    test('divideDecimal128 gives 34 significant digits, half-even, normalised', () {
      expect(d('1').divideDecimal128(d('3')).toPlainString(), '0.3333333333333333333333333333333333');
      expect(d('2').divideDecimal128(d('3')).toPlainString(), '0.6666666666666666666666666666666667');
      expect(d('10').divideDecimal128(d('4')).toPlainString(), '2.5');
      expect(d('-10').divideDecimal128(d('4')).toPlainString(), '-2.5');
      expect(d('100').divideDecimal128(d('-0.5')).toPlainString(), '-200');
      expect(ExactDecimal.zero.divideDecimal128(d('7')).toPlainString(), '0');
      expect(() => d('1').divideDecimal128(ExactDecimal.zero), throwsArgumentError);
    });
  });

  group('scale and representation', () {
    test('movePointRight / movePointLeft never leave a negative scale', () {
      expect(d('1.23').movePointRight(2).toPlainString(), '123');
      expect(d('1.23').movePointRight(4).toPlainString(), '12300');
      expect(d('1.23').movePointRight(4).scale, 0);
      expect(d('123').movePointLeft(2).toPlainString(), '1.23');
      expect(d('1e3').movePointLeft(1).toPlainString(), '100');
    });
    test('stripTrailingZeros and toPlainString', () {
      expect(d('1.2300').stripTrailingZeros().toPlainString(), '1.23');
      expect(d('100').stripTrailingZeros().scale, -2);
      expect(d('100').stripTrailingZeros().toPlainString(), '100');
      expect(d('0.000').stripTrailingZeros().scale, 0);
      expect(d('-0.05').toPlainString(), '-0.05');
      expect(d('0.005').toString(), '0.005');
    });
    test('exact integer conversion throws on fractions and 64-bit overflow', () {
      expect(d('42.00').toIntExact(), 42);
      expect(d('-9223372036854775808').toIntExact(), -0x8000000000000000);
      expect(() => d('9223372036854775808').toIntExact(), throwsA(isA<ArithmeticException>()));
      expect(() => d('1.5').toIntExact(), throwsA(isA<ArithmeticException>()));
      expect(d('9223372036854775808').toBigIntExact(), BigInt.parse('9223372036854775808'));
      expect(() => d('0.1').toBigIntExact(), throwsA(isA<ArithmeticException>()));
      expect(d('2.25').toDouble(), 2.25);
    });
  });

  group('comparison and equality', () {
    test('compareTo compares values; == also requires the same scale', () {
      expect(d('2.0').compareTo(d('2.00')), 0);
      expect(d('2.0') == d('2.00'), isFalse);
      expect(d('2.0') == d('2.0'), isTrue);
      expect(d('2.0').hashCode == d('2.0').hashCode, isTrue);
      expect(d('1.9') < d('2'), isTrue);
      expect(d('2') <= d('2.00'), isTrue);
      expect(d('-1') > d('-1.01'), isTrue);
      expect(d('3') >= d('3.0'), isTrue);
    });
  });
}
