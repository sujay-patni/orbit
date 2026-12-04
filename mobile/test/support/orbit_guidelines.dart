import 'package:flutter_test/flutter_test.dart';

/// Reusable accessibility checks for Orbit components and screens.
Future<void> expectMeetsOrbitGuidelines(WidgetTester tester) async {
  await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
  await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
  await expectLater(tester, meetsGuideline(textContrastGuideline));
}
