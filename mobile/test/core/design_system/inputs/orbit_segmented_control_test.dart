import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/core/design_system/inputs/orbit_segmented_control.dart';

void main() {
  testWidgets('choices stay equal-sized at 200% text and report the selected value', (tester) async {
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    var selected = 0;
    await tester.pumpWidget(
      MaterialApp(
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(textScaler: const TextScaler.linear(2), disableAnimations: true),
          child: child!,
        ),
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, setState) => OrbitSegmentedControl<int>(
              segments: const [
                OrbitSegment(0, 'Expense'),
                OrbitSegment(1, 'Supplemental income'),
                OrbitSegment(2, 'Transfer'),
              ],
              selected: selected,
              onChanged: (value) => setState(() => selected = value),
            ),
          ),
        ),
      ),
    );

    final buttons = find.byType(TextButton);
    expect(buttons, findsNWidgets(3));
    final sizes = [for (var i = 0; i < 3; i++) tester.getSize(buttons.at(i))];
    expect(sizes.map((size) => size.width), everyElement(closeTo(120, 1)));
    expect(tester.getSize(find.byType(SegmentedButton<int>)).height, greaterThanOrEqualTo(48));

    await tester.tap(find.text('Supplemental income'));
    await tester.pump();
    expect(selected, 1);
    expect(tester.widget<SegmentedButton<int>>(find.byType(SegmentedButton<int>)).selected, {1});
    expect(tester.takeException(), isNull);
    await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    await expectLater(tester, meetsGuideline(textContrastGuideline));
  });
}
