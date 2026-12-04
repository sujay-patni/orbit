import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/core/design_system/motion/orbit_dialog.dart';
import 'package:orbit/core/design_system/pickers/orbit_sheet.dart';

import '../../../support/orbit_guidelines.dart';

void main() {
  testWidgets('sheet opens over a stable page, supports back, and returns a selection', (tester) async {
    String? selected;
    var returned = false;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () async {
                selected = await showOrbitSheet<String>(
                  context,
                  title: 'Choose',
                  height: OrbitSheetHeight.half,
                  onBack: () => returned = true,
                  builder: (context) => TextButton(
                    onPressed: () => Navigator.pop(context, 'cash'),
                    child: const Text('Cash'),
                  ),
                );
              },
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    );

    final open = find.text('Open');
    final original = tester.getRect(open);
    await tester.tap(open);
    await tester.pumpAndSettle();
    expect(tester.getRect(open), original);
    await expectMeetsOrbitGuidelines(tester);
    await tester.tap(find.byTooltip('Back'));
    expect(returned, isTrue);
    await tester.tap(find.text('Cash'));
    await tester.pumpAndSettle();
    expect(selected, 'cash');
    expect(tester.getRect(open), original);
  });

  testWidgets('sheet and dialog routes use zero durations when animations are disabled', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(disableAnimations: true),
          child: child!,
        ),
        home: Scaffold(
          body: Builder(
            builder: (context) => Column(
              children: [
                TextButton(
                  onPressed: () => unawaited(
                    showOrbitSheet<void>(context, title: 'Sheet title', builder: (_) => const Text('Body')),
                  ),
                  child: const Text('Sheet'),
                ),
                TextButton(
                  onPressed: () => unawaited(
                    showOrbitDialog<void>(context, builder: (_) => const AlertDialog(title: Text('Dialog title'))),
                  ),
                  child: const Text('Dialog'),
                ),
              ],
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Sheet'));
    await tester.pumpAndSettle();
    final sheet = ModalRoute.of(tester.element(find.text('Sheet title')))!;
    expect(sheet.transitionDuration, Duration.zero);
    expect(sheet.reverseTransitionDuration, Duration.zero);

    await tester.tap(find.byTooltip('Close'));
    await tester.pumpAndSettle();
    expect(find.text('Sheet title'), findsNothing);
    await tester.tap(find.text('Dialog'));
    await tester.pumpAndSettle();
    final dialog = ModalRoute.of(tester.element(find.text('Dialog title')))!;
    expect(dialog.transitionDuration, Duration.zero);
    expect(dialog.reverseTransitionDuration, Duration.zero);
  });
}
