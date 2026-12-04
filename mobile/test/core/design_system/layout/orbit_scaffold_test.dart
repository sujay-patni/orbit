import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/core/design_system/layout/orbit_scaffold.dart';
import 'package:orbit/core/theme/theme.dart';

void main() {
  testWidgets('header stays centered and has a fixed height with different actions and insets', (tester) async {
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1;
    tester.view.padding = const FakeViewPadding(left: 28, top: 24);
    addTearDown(tester.view.reset);
    final actions = [
      OrbitHeaderAction(icon: Icons.edit, label: 'Edit', onPressed: () {}),
      OrbitHeaderAction(icon: Icons.delete, label: 'Delete', onPressed: () {}),
    ];

    for (final leading in [OrbitLeading.back, OrbitLeading.close, OrbitLeading.none]) {
      for (var count = 0; count <= actions.length; count++) {
        await tester.pumpWidget(
          MaterialApp(
            home: OrbitScaffold(
              title: 'Entries',
              leading: leading,
              actions: actions.take(count).toList(),
              body: const SizedBox.expand(key: ValueKey('body')),
            ),
          ),
        );
        expect(tester.getCenter(find.text('Entries')).dx, 180);
        expect(tester.getTopLeft(find.byKey(const ValueKey('body'))).dy, 24 + OrbitDimensions.headerHeight);
      }
    }
  });

  testWidgets('extra header actions are reachable from overflow', (tester) async {
    var selected = false;
    await tester.pumpWidget(
      MaterialApp(
        home: OrbitScaffold(
          title: 'Entries',
          actions: [
            OrbitHeaderAction(icon: Icons.add, label: 'Add', onPressed: () {}),
            OrbitHeaderAction(icon: Icons.edit, label: 'Edit', onPressed: () {}),
            OrbitHeaderAction(icon: Icons.delete, label: 'Delete', onPressed: () => selected = true),
          ],
          body: const SizedBox.expand(),
        ),
      ),
    );

    await tester.tap(find.byTooltip('More actions'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete'));
    await tester.pumpAndSettle();
    expect(selected, isTrue);
  });

  testWidgets('shared header controls have accessible targets and labels at large text sizes', (tester) async {
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(textScaler: const TextScaler.linear(2)),
          child: child!,
        ),
        home: OrbitScaffold(
          title: 'An intentionally long title',
          leading: OrbitLeading.back,
          actions: [
            OrbitHeaderAction(icon: Icons.add, label: 'Add', onPressed: () {}),
          ],
          body: const SizedBox.expand(),
        ),
      ),
    );

    expect(tester.takeException(), isNull);
    await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    await expectLater(tester, meetsGuideline(textContrastGuideline));
  });
}
