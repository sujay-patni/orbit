import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/app/route_table.dart';
import 'package:orbit/core/design_system/catalogue/design_catalogue_screen.dart';

import '../../../support/design_host.dart';

void main() {
  test('the catalogue route exists only in debug builds', () {
    expect(designCatalogueRoutes(debug: false), isEmpty);
    expect(designCatalogueRoutes(debug: true).keys, [designCatalogueRoute]);
    expect(RouteTable.patterns, contains(designCatalogueRoute), reason: 'tests run as a debug build');
  });

  testWidgets('catalogue renders in both themes and opens the inline keypad without moving the page', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(designHost(const DesignCatalogueScreen()));
    expect(tester.takeException(), isNull);
    await tester.tap(find.text('Light'));
    await tester.pumpAndSettle();
    expect(Theme.of(tester.element(find.text('Theme'))).brightness, Brightness.light);

    await tester.scrollUntilVisible(find.text('Inline keypad'), 200);
    await tester.ensureVisible(find.text('Inline keypad'));
    await tester.pumpAndSettle();
    final title = tester.getRect(find.text('Design catalogue'));
    await tester.tap(find.text('Inline keypad'));
    await tester.pumpAndSettle();
    expect(find.text('Done'), findsOneWidget);
    expect(tester.getRect(find.text('Design catalogue')), title);
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();
    expect(find.text('Done'), findsNothing);
  });
}
