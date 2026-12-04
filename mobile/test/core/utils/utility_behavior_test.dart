import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/core/utils/checked_math.dart';
import 'package:orbit/core/utils/collections.dart';
import 'package:orbit/core/utils/parsing.dart';
import 'package:orbit/core/utils/preconditions.dart';

void main() {
  test('Java round preserves large integral doubles rather than adding a rounded half', () {
    expect(roundHalfUp(4503599627370497.0), 4503599627370497);
    expect(roundHalfUp(4503599627370495.5), 4503599627370496);
    expect(roundHalfUp(2.5), 3);
    expect(roundHalfUp(-2.5), -2);
    expect(roundHalfUp(0.5), 1);
    expect(roundHalfUp(-0.5), 0);
    expect(roundHalfUp(0.49999999999999994), 0);
  });
  test('Java round saturates non-finite and out-of-range values', () {
    expect(roundHalfUp(double.nan), 0);
    expect(roundHalfUp(double.infinity), 9223372036854775807);
    expect(roundHalfUp(double.negativeInfinity), -9223372036854775807 - 1);
    expect(roundHalfUp(1e30), 9223372036854775807);
    expect(roundHalfUp(-1e30), -9223372036854775807 - 1);
  });
  characteriseHelpers();
}

// Characterisation of the remaining helpers (R0): these pin today's behaviour so the helpers can be renamed
// and moved without any change in results.
void characteriseHelpers() {
  group('stable sorting', () {
    test('sortedStable keeps the input order of equal keys', () {
      final items = [(1, 'a'), (0, 'b'), (1, 'c'), (0, 'd'), (1, 'e')];
      expect(sortedStable(items, (x, y) => x.$1.compareTo(y.$1)).map((e) => e.$2).join(), 'bdace');
    });
    test('sortedStable returns a new list and leaves the input unchanged', () {
      final items = [3, 1, 2];
      final sorted = sortedStable(items, (a, b) => a.compareTo(b));
      expect(sorted, [1, 2, 3]);
      expect(items, [3, 1, 2]);
      expect(sortedStable(<int>[], (a, b) => a.compareTo(b)), isEmpty);
    });
    test('sortedByStable sorts by key ascending and descending, ties in input order', () {
      final items = ['bb', 'a', 'cc', 'd', 'eee'];
      expect(sortedByStable(items, (s) => s.length), ['a', 'd', 'bb', 'cc', 'eee']);
      expect(sortedByStable(items, (s) => s.length, descending: true), ['eee', 'bb', 'cc', 'a', 'd']);
    });
  });

  group('collections', () {
    test('distinctBy keeps the first occurrence of each key, in order', () {
      expect(distinctBy(['apple', 'avocado', 'banana', 'blueberry', 'cherry'], (s) => s[0]), [
        'apple',
        'banana',
        'cherry',
      ]);
      expect(distinctBy(<String>[], (s) => s), isEmpty);
    });
    test('maxByFirst returns the first element with the greatest key and throws on empty', () {
      expect(maxByFirst([(1, 'a'), (3, 'b'), (2, 'c'), (3, 'd')], (e) => e.$1).$2, 'b');
      expect(maxByFirst([(-5, 'x')], (e) => e.$1).$2, 'x');
      expect(() => maxByFirst(<int>[], (e) => e), throwsStateError);
    });
    test('singleWhere returns the only match and throws on none or many', () {
      expect(singleWhere([1, 2, 3], (v) => v == 2), 2);
      expect(
        () => singleWhere([1, 2, 3], (v) => v > 5),
        throwsA(isA<StateError>().having((e) => e.message, 'message', 'No element matches')),
      );
      expect(
        () => singleWhere([1, 2, 3], (v) => v > 1),
        throwsA(isA<StateError>().having((e) => e.message, 'message', 'More than one element matches')),
      );
      expect(singleWhere<int?>([null, 1], (v) => v == null), isNull);
    });
    test('groupByOrdered keeps first-seen key order and input order within a group', () {
      final g = groupByOrdered(['b1', 'a1', 'b2', 'c1', 'a2'], (s) => s[0]);
      expect(g.keys, ['b', 'a', 'c']);
      expect(g['b'], ['b1', 'b2']);
      expect(g['a'], ['a1', 'a2']);
      expect(groupByOrdered(<String>[], (s) => s), isEmpty);
    });
  });

  group('checked arithmetic', () {
    const maxInt = 0x7fffffffffffffff;
    const minInt = -0x8000000000000000;
    test('addExact adds and throws on 64-bit overflow', () {
      expect(addExact(2, 3), 5);
      expect(addExact(-2, -3), -5);
      expect(addExact(maxInt, minInt), -1);
      expect(addExact(maxInt - 1, 1), maxInt);
      expect(() => addExact(maxInt, 1), throwsA(isA<OverflowError>()));
      expect(() => addExact(minInt, -1), throwsA(isA<OverflowError>()));
    });
    test('subtractExact subtracts and throws on 64-bit overflow', () {
      expect(subtractExact(5, 3), 2);
      expect(subtractExact(minInt + 1, 1), minInt);
      expect(subtractExact(-1, maxInt), minInt);
      expect(() => subtractExact(minInt, 1), throwsA(isA<OverflowError>()));
      expect(() => subtractExact(maxInt, -1), throwsA(isA<OverflowError>()));
      expect(() => subtractExact(0, minInt), throwsA(isA<OverflowError>()));
    });
    test('OverflowError text is unchanged', () {
      expect(OverflowError().toString(), 'ArithmeticException: long overflow');
    });
    test('the 64-bit minimum constant', () {
      expect(int64Min, minInt);
    });
  });

  group('rule checks', () {
    test('require passes silently or throws a RuleViolation carrying the message', () {
      require(true, 'never shown');
      expect(
        () => require(false, 'Amount must be positive'),
        throwsA(isA<RuleViolation>().having((e) => e.message, 'message', 'Amount must be positive')),
      );
      expect(RuleViolation('shown as is').toString(), 'shown as is');
    });
  });

  group('text helpers', () {
    test('equalsIgnoreCase compares letters without case and requires equal length', () {
      expect(equalsIgnoreCase('Rent', 'rENT'), isTrue);
      expect(equalsIgnoreCase('Rent', 'Rent '), isFalse);
      expect(equalsIgnoreCase('', ''), isTrue);
      expect(equalsIgnoreCase('a', 'b'), isFalse);
    });
    test('isBlank is true for empty and whitespace-only strings', () {
      expect(isBlank(''), isTrue);
      expect(isBlank('  \t\n'), isTrue);
      expect(isBlank(' '), isTrue);
      expect(isBlank(' x '), isFalse);
    });
    test('long parsing accepts an optional sign and ASCII digits only', () {
      expect(parseIntOrNull('42'), 42);
      expect(parseIntOrNull('+42'), 42);
      expect(parseIntOrNull('-0'), 0);
      expect(parseIntOrNull('007'), 7);
      expect(parseIntOrNull('9223372036854775807'), 0x7fffffffffffffff);
      expect(parseIntOrNull('-9223372036854775808'), -0x8000000000000000);
      for (final bad in ['', ' 1', '1 ', '1.0', '0x1F', '1e3', '+', '-', '١٢', '9223372036854775808']) {
        expect(parseIntOrNull(bad), isNull, reason: bad);
      }
    });
    test('int parsing is limited to the 32-bit range', () {
      expect(parseInt32OrNull('2147483647'), 2147483647);
      expect(parseInt32OrNull('-2147483648'), -2147483648);
      expect(parseInt32OrNull('2147483648'), isNull);
      expect(parseInt32OrNull('-2147483649'), isNull);
      expect(parseInt32OrNull('x'), isNull);
    });
  });

  group('double to integer conversion', () {
    test('to 64-bit truncates toward zero and saturates; NaN is 0', () {
      expect(truncateToInt(2.9), 2);
      expect(truncateToInt(-2.9), -2);
      expect(truncateToInt(double.nan), 0);
      expect(truncateToInt(double.infinity), 0x7fffffffffffffff);
      expect(truncateToInt(double.negativeInfinity), -0x8000000000000000);
      expect(truncateToInt(1e300), 0x7fffffffffffffff);
      expect(truncateToInt(-1e300), -0x8000000000000000);
    });
    test('to 32-bit truncates toward zero and saturates; NaN is 0', () {
      expect(truncateToInt32(2.9), 2);
      expect(truncateToInt32(-2.9), -2);
      expect(truncateToInt32(double.nan), 0);
      expect(truncateToInt32(3e9), 0x7fffffff);
      expect(truncateToInt32(-3e9), -0x80000000);
      expect(truncateToInt32(2147483647.0), 0x7fffffff);
      expect(truncateToInt32(-2147483648.0), -0x80000000);
    });
    test('half-up rounding of negative ties and fractions', () {
      expect(roundHalfUp(-1.5), -1);
      expect(roundHalfUp(-1.6), -2);
      expect(roundHalfUp(1.4999), 1);
      expect(roundHalfUp(-0.0), 0);
    });
  });
}
