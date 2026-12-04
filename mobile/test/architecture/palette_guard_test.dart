import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// F9 r5 B3: feature code takes colours from the theme (`ColorScheme`, `OrbitTokens`, `MoneyColors`), never
/// from the dark-only `Palette`, which once painted dark-theme white on the light theme.
const _allowed = {
  // The lock/loading gate stays dark in both themes to match Android's `cover` window background.
  'lib/features/security/presentation/security_host.dart',
};

void main() {
  test('no Palette constants in lib/features outside the allow-listed lock gate', () {
    final offenders = <String>[];
    for (final f in Directory('lib/features').listSync(recursive: true).whereType<File>()) {
      final path = f.path.replaceAll(r'\', '/');
      if (!path.endsWith('.dart') || _allowed.contains(path)) continue;
      final lines = f.readAsLinesSync();
      for (var i = 0; i < lines.length; i++) {
        if (RegExp(r'\bPalette\.').hasMatch(lines[i])) offenders.add('$path:${i + 1}');
      }
    }
    expect(offenders, isEmpty, reason: 'Use ColorScheme roles or OrbitTokens instead of Palette.');
  });
}
