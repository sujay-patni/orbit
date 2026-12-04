import 'package:flutter_test/flutter_test.dart';

import 'dart_sources.dart';

/// F1 PLAN §14.3: Flutter keeps any `SnackBar` with an action on screen until it is tapped, ignoring its
/// duration. `OrbitSnackBar.showWithAction` sets the timeout and the TalkBack behaviour, so it is the only
/// place allowed to build a `SnackBarAction`.
const _helper = 'lib/core/design_system/feedback/orbit_snack_bar.dart';

void main() {
  test('SnackBarAction is built only by OrbitSnackBar', () {
    final offenders = <String>[];
    for (final file in dartSources('lib')) {
      final path = file.path.replaceAll(r'\', '/');
      if (path == _helper) continue;
      final lines = file.readAsLinesSync();
      for (var i = 0; i < lines.length; i++) {
        if (lines[i].contains('SnackBarAction(')) offenders.add('$path:${i + 1}');
      }
    }
    expect(offenders, isEmpty, reason: 'Use OrbitSnackBar.showWithAction for a snackbar with an action.');
  });
}
