import 'dart:async';

import 'package:flutter/material.dart';
import 'package:orbit/core/design_system/display/orbit_list_row.dart';
import 'package:orbit/core/design_system/layout/orbit_scaffold.dart';
import 'package:orbit/core/design_system/layout/orbit_section.dart';
import 'package:orbit/core/design_system/page_frame.dart';
import 'package:orbit/core/modules/module_scope.dart';
import 'package:orbit/core/modules/module_state.dart';
import 'package:orbit/core/theme/theme.dart';
import 'package:orbit/features/capture/capture.dart' show CaptureReads;

// Matches the current migration package version (mobile/pubspec.yaml).
const orbitDisplayVersion = '0.6.0';

/// The app's tools, preferences and support routes (DESIGN-OVERHAUL §3.3): flat groups of 56 dp rows with
/// an outline icon and one label, no chevrons, and a trailing status where one exists.
class MoreScreen extends StatelessWidget {
  const MoreScreen({super.key, this.captureReads});

  /// F7's read-only Capture queries; the Capture row shows "N to review" from them. Null in hosts without
  /// a database, where the row shows no status.
  final CaptureReads? captureReads;

  /// Visible row height (between F1 §15's 48 dp and the reference's ~64 dp).
  static const rowHeight = 56.0;

  static const tools = <(String, IconData, String)>[
    ('Goals', Icons.savings_outlined, 'goals'),
    ('People', Icons.group_outlined, 'people'),
    ('Rules', Icons.category_outlined, 'rules'),
    ('Capture', Icons.move_to_inbox_outlined, 'capture'),
    ('Monthly review', Icons.fact_check_outlined, 'monthly-review'),
    ('Agents', Icons.smart_toy_outlined, 'agents'),
  ];

  static const app = <(String, IconData, String)>[
    ('Settings', Icons.settings_outlined, 'settings'),
    ('Backup & restore', Icons.backup_outlined, 'backup'),
    ('Privacy & security', Icons.lock_outlined, 'privacy'),
    ('Help', Icons.help_outline, 'help'),
    ('Feedback', Icons.feedback_outlined, 'feedback'),
  ];

  static const tiles = [...tools, ...app];

  static List<(String, IconData, String)> visibleTiles(ModuleState modules) => [
    for (final tile in tiles)
      if (moduleForRoute(tile.$3) case final module? when !modules.isOn(module)) ...[] else tile,
  ];

  /// The Capture row's status text for [open] items to review; null when there is nothing to show.
  static String? captureStatus(int? open) => open == null || open <= 0 ? null : '$open to review';

  @override
  Widget build(BuildContext context) {
    final visible = visibleTiles(ModuleScope.of(context));
    Widget row((String, IconData, String) tile) {
      final reads = captureReads;
      final trailing = tile.$3 == 'capture' && reads != null ? _CaptureStatus(reads: reads) : null;
      return ConstrainedBox(
        key: ValueKey('more.${tile.$3}'),
        constraints: const BoxConstraints(minHeight: rowHeight),
        child: OrbitListRow(
          headline: tile.$1,
          leading: Icon(tile.$2, size: 24),
          trailing: trailing,
          onTap: () => unawaited(OrbitShell.of(context).nav.push<void>(tile.$3)),
        ),
      );
    }

    return PageFrame(
      route: 'more',
      child: Column(
        children: [
          const OrbitHeader(title: 'More', leading: OrbitLeading.none),
          Expanded(
            child: ListView(
              // Explicit: a null padding would add the status-bar inset again under the bar (§3.9).
              padding: EdgeInsets.zero,
              children: [
                OrbitSection(
                  title: 'Tools',
                  first: true,
                  children: [for (final tile in visible.where(tools.contains)) row(tile)],
                ),
                OrbitSection(title: 'App', children: [for (final tile in app) row(tile)]),
                Padding(
                  padding: const EdgeInsets.all(OrbitSpacing.l),
                  child: Text(
                    'Orbit $orbitDisplayVersion',
                    textAlign: TextAlign.center,
                    style: OrbitText.dim(context, OrbitText.caption),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// "N to review" beside Capture, kept current from F7's change stream. Shows nothing while loading, when
/// Capture is not set up, on error, or with nothing open.
class _CaptureStatus extends StatefulWidget {
  const _CaptureStatus({required this.reads});
  final CaptureReads reads;
  @override
  State<_CaptureStatus> createState() => _CaptureStatusState();
}

class _CaptureStatusState extends State<_CaptureStatus> {
  StreamSubscription<void>? _changes;
  int? _open;
  int _epoch = 0;

  @override
  void initState() {
    super.initState();
    _changes = widget.reads.attentionChanges.listen((_) => unawaited(_refresh()));
    unawaited(_refresh());
  }

  Future<void> _refresh() async {
    final epoch = ++_epoch;
    int? open;
    try {
      open = (await widget.reads.attentionCounts())?.open;
    } catch (_) {
      open = null;
    }
    if (mounted && epoch == _epoch) setState(() => _open = open);
  }

  @override
  void dispose() {
    unawaited(_changes?.cancel());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final status = MoreScreen.captureStatus(_open);
    if (status == null) return const SizedBox.shrink();
    return Text(
      status,
      key: const ValueKey('more.capture.status'),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: OrbitText.dim(context, OrbitText.rowSecondary),
    );
  }
}

/// Selectable help and information with the standard tab bar.
class MoreInfoScreen extends StatelessWidget {
  const MoreInfoScreen({super.key, required this.route});
  final String route;

  static (String, String) content(String route) => switch (route) {
    'pcManager' => (
      'PC Manager',
      'PC access is not available yet. Use Backup to export your data as an Orbit backup or CSV file.',
    ),
    'style' => (
      'Style',
      'Orbit uses a black background, green accents and red expenses. Additional styles are not available yet.',
    ),
    'feedback' => (
      'Feedback',
      'Orbit $orbitDisplayVersion\nRecord the screen, action and expected result when reporting a problem.',
    ),
    _ => (
      'Help',
      'Add entries with + on the Trans. tab. Choose Income, Expense or Transfer, enter an amount, then select a category and account.\n\nUse Stats to explore spending and Accounts to see balances and card statement cycles.\n\nYour data stays on this phone. Use Backup regularly to save an Orbit backup.',
    ),
  };

  @override
  Widget build(BuildContext context) {
    final (title, body) = content(route);
    return PageFrame(
      route: route,
      child: Column(
        children: [
          OrbitTopBar(title: title, back: true),
          Padding(
            padding: const EdgeInsets.all(23),
            child: SizedBox(
              width: double.infinity,
              child: SelectableText(
                body,
                style: Theme.of(context).textTheme.bodyMedium,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
