import 'package:flutter_test/flutter_test.dart';

import 'dart_sources.dart';

/// F1 PLAN §12.1, DESIGN-STANDARDS §1: feature code takes colours from the theme's `ColorScheme` or
/// `OrbitTokens` and text from the `TextTheme` or `OrbitText` roles. Hex colours are not allowed under
/// `lib/features/`; inline `TextStyle(` may only go down. When you remove some, lower [_textStyleCeiling]
/// in the same change.
const _textStyleCeiling = 235;

void main() {
  int count(String literal) => [
    for (final file in dartSources('lib/features')) literal.allMatches(file.readAsStringSync()).length,
  ].fold(0, (a, b) => a + b);

  test('feature code has no hex colours', () {
    expect(count('Color(0x'), 0, reason: 'Use Theme.of(context).colorScheme or OrbitTokens.of(context).');
  });

  test('inline TextStyle( in feature code does not grow', () {
    expect(
      count('TextStyle('),
      lessThanOrEqualTo(_textStyleCeiling),
      reason: 'Use Theme.of(context).textTheme or an OrbitText role with copyWith.',
    );
  });
}
