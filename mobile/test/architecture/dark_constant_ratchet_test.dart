import 'package:flutter_test/flutter_test.dart';

import 'dart_sources.dart';

/// F1 PLAN §15 D22/D23: `Palette`, `MoneyColors` and `chartColors` are dark-theme constants. Painted in the
/// light theme they fall to 1.7–2.6:1, so code reads `ColorScheme` or `OrbitTokens.of(context)` instead.
/// The lines below are the uses left after F1 §15, per file; they may only go down. When you remove some,
/// lower or delete the entry in the same change. A file not listed may have none.
const _remaining = {
  // Splash before the theme exists.
  'lib/main.dart': 1,
  // `typeColor`, the dark-only helper kept for two feature callers until F9's sweep (use `typeColorOf`).
  'lib/core/design_system/components.dart': 3,
  'lib/app/orbit_app.dart': 5,
  // The lock/loading gate stays dark in both themes to match Android's `cover` window background.
  'lib/features/security/presentation/security_host.dart': 3,
  // Feature files: F9's sweep (or each owning ticket) via R1.
  'lib/features/settings/presentation/tag_screen.dart': 1,
  'lib/features/settings/presentation/category_settings_screen.dart': 1,
  'lib/features/home/presentation/home_card_view.dart': 2,
  'lib/features/capture/presentation/capture_inbox_screen.dart': 1,
  'lib/features/transactions/presentation/trash_screen.dart': 3,
  'lib/features/transactions/presentation/memo_screen.dart': 2,
  'lib/features/stats/presentation/stats_screen.dart': 1,
  'lib/features/investments/presentation/investments_widgets.dart': 3,
};

final _pattern = RegExp(r'\b(Palette|MoneyColors)\.|\bchartColors\b');

void main() {
  test('dark-only colour constants stay in the theme and do not spread', () {
    final grown = <String>[];
    for (final file in dartSources('lib')) {
      final path = file.path.replaceAll(r'\', '/');
      if (path == 'lib/core/theme/theme.dart') continue;
      final lines = file.readAsLinesSync().where(_pattern.hasMatch).length;
      final allowed = _remaining[path] ?? 0;
      if (lines > allowed) grown.add('$path: $lines lines (allowed $allowed)');
    }
    expect(
      grown,
      isEmpty,
      reason: 'Use Theme.of(context).colorScheme or OrbitTokens.of(context) (income, expense, chart, …).',
    );
  });
}
