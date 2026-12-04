import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/core/design_system/design_system.dart';

import '../../../support/design_host.dart';

/// Owner sign-off, 4 Dec 2026: in the search sheet, the "Search category" hint sat above the search icon and
/// the Close button. The hint and typed query must share their vertical centre (within 1 dp), and the header
/// keeps its 48 dp minimum.
List<PickerGroup<String>> _many() => [
  for (final g in ['Food', 'Home', 'Travel'])
    PickerGroup(
      label: g,
      items: [for (var i = 0; i < 4; i++) PickerItem(value: '$g$i', label: '$g item $i')],
    ),
];

Future<void> _open(WidgetTester tester, {required Brightness brightness, required double textScale}) async {
  tester.view.physicalSize = const Size(360, 800);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    designHost(
      Builder(
        builder: (context) => Scaffold(
          body: Center(
            child: TextButton(
              onPressed: () => showOrbitPickerSheet<String>(
                context,
                tall: true,
                builder: (context, select, close) =>
                    OrbitTwoLevelPicker<String>(title: 'Category', groups: _many(), onSelect: select, onClose: close),
              ),
              child: const Text('Open'),
            ),
          ),
        ),
      ),
      brightness: brightness,
      textScale: textScale,
    ),
  );
  await tester.tap(find.text('Open'));
  await tester.pumpAndSettle();
}

void _expectCentred(WidgetTester tester, Finder text, String what) {
  final textY = tester.getCenter(text).dy;
  final closeY = tester.getCenter(find.widgetWithIcon(IconButton, Icons.close)).dy;
  final iconY = tester.getCenter(find.byIcon(Icons.search)).dy;
  expect(textY, closeTo(closeY, 1), reason: '$what vs Close button');
  expect(textY, closeTo(iconY, 1), reason: '$what vs search icon');
}

void main() {
  for (final brightness in Brightness.values) {
    for (final textScale in [1.0, 1.3]) {
      testWidgets('search header text is centred with its icons (${brightness.name}, ${textScale}x, 360 dp)', (
        tester,
      ) async {
        await _open(tester, brightness: brightness, textScale: textScale);

        final field = find.byType(TextField);
        expect(field, findsOneWidget, reason: 'more than six items shows the search header');
        expect(tester.widget<TextField>(field).autofocus, isFalse);
        expect(tester.getSize(field).height, greaterThanOrEqualTo(48));
        expect(tester.getSize(find.widgetWithIcon(IconButton, Icons.close)).height, greaterThanOrEqualTo(48));

        _expectCentred(tester, find.text('Search category'), 'hint');

        await tester.enterText(field, 'item');
        await tester.pumpAndSettle();
        _expectCentred(tester, find.byType(EditableText), 'typed query');
        expect(find.text('Food item 0', findRichText: true), findsOneWidget, reason: 'search still filters');
      });
    }
  }
}
