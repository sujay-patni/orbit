import 'package:flutter/material.dart';
import 'package:orbit/core/design_system/design_system.dart';
import 'package:orbit/features/onboarding/sample/sample_launcher.dart';

/// Entry points live in Welcome and Help. No launcher is provided to the sample tree.
class SampleDataEntry extends InheritedWidget {
  const SampleDataEntry({super.key, required this.enter, required super.child});
  final Future<void> Function(SampleProfile profile) enter;

  static SampleDataEntry? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<SampleDataEntry>();

  @override
  bool updateShouldNotify(SampleDataEntry oldWidget) => oldWidget.enter != enter;
}

class SampleBanner extends StatelessWidget {
  const SampleBanner({super.key, required this.leave});
  final Future<void> Function() leave;

  Future<void> _confirm(BuildContext context) async {
    final approved = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete sample data and start setup?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Leave')),
        ],
      ),
    );
    if (context.mounted && approved == true) await leave();
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Material(
      color: colors.secondaryContainer,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: OrbitSpacing.gutter),
        child: Row(
          children: [
            Expanded(
              child: Text(
                'Sample data · Changes here are temporary',
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(color: colors.onSecondaryContainer),
              ),
            ),
            TextButton(
              onPressed: () => _confirm(context),
              style: TextButton.styleFrom(minimumSize: const Size(64, OrbitDimensions.touchTarget)),
              child: const Text('Leave'),
            ),
          ],
        ),
      ),
    );
  }
}

class SampleRestartScreen extends StatelessWidget {
  const SampleRestartScreen({super.key, required this.entering, required this.close});
  final bool entering;
  final Future<void> Function() close;

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: false,
    child: OrbitScaffold(
      title: 'Reopen Orbit',
      leading: OrbitLeading.none,
      body: Padding(
        padding: const EdgeInsets.all(OrbitSpacing.gutter),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              entering
                  ? 'Close and reopen Orbit to try sample data.'
                  : 'Close and reopen Orbit to delete sample data and start setup.',
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: OrbitSpacing.l),
            OrbitButton.primary(label: 'Close Orbit', onPressed: close),
          ],
        ),
      ),
    ),
  );
}
