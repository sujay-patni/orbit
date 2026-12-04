import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// F9 A, R1 ruling 16: hand-written font sizes may only go down. New code uses `OrbitText` roles from
/// `core/theme/theme.dart` (the one file allowed to define sizes). When you remove literals, lower [_ceiling]
/// to the new count in the same change.
const _ceiling = 219;

void main() {
  test('raw fontSize: literals in lib/ do not grow', () {
    final pattern = RegExp(r'\bfontSize:');
    final counts = <String, int>{};
    for (final f in Directory(
      'lib',
    ).listSync(recursive: true).whereType<File>()) {
      final path = f.path.replaceAll(r'\', '/');
      if (!path.endsWith('.dart') || path.endsWith('.g.dart') || path == 'lib/core/theme/theme.dart') {
        continue;
      }
      final n = pattern.allMatches(f.readAsStringSync()).length;
      if (n > 0) counts[path] = n;
    }
    final total = counts.values.fold(0, (a, b) => a + b);
    final top = (counts.entries.toList()..sort((a, b) => b.value.compareTo(a.value)))
        .take(5)
        .map((e) => '${e.key}: ${e.value}');
    expect(
      total,
      lessThanOrEqualTo(_ceiling),
      reason:
          'Use OrbitText roles (core/theme/theme.dart) instead of fontSize: literals. Most literals in: ${top.join(', ')}',
    );
  });
}
