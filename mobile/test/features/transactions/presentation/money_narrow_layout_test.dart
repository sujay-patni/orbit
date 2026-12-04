import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../money_goal_fixture.dart';
import '../money_harness.dart';

void main() {
  Future<void> narrow(WidgetTester t) async {
    t.view.physicalSize = const Size(360, 640);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
  }

  // The backup reminder renders only on Transactions (covered by the shell
  // and Transactions narrow tests); these routes must fit 360dp at 3x text.
  testWidgets('Home with real Goals fits 360dp at 3x text', (t) async {
    await narrow(t);
    final h = MoneyHarness();
    await h.boot(t, 'home', textScale: 3);
    await reserve(t, h, 2500);
    expect(t.takeException(), isNull);
    await h.close(t);
  });

  testWidgets('AccountEdit (existing card form) fits 360dp at 3x text', (
    t,
  ) async {
    await narrow(t);
    final h = MoneyHarness();
    await h.boot(t, 'accountEdit/cash', previous: 'accounts', textScale: 3);
    expect(find.text('Save'), findsOneWidget);
    await t.drag(find.byType(Scrollable).first, const Offset(0, -2000));
    await h.settle(t);
    expect(t.takeException(), isNull);
    await h.close(t);
  });
}
