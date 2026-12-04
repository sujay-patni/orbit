import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../money_harness.dart';

void main() {
  for (final scale in [1.0, 3.0]) {
    testWidgets(
      'Transactions toolbar fits 360dp at ${scale}x with minimum touch targets',
      (t) async {
        t.view.physicalSize = const Size(360, 640);
        t.view.devicePixelRatio = 1;
        addTearDown(t.view.resetPhysicalSize);
        addTearDown(t.view.resetDevicePixelRatio);
        final h = MoneyHarness();
        await h.boot(t, 'txs');
        t.platformDispatcher.textScaleFactorTestValue = scale;
        addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
        await t.pumpAndSettle();
        expect(t.takeException(), isNull);
        final previous = t.getSize(find.bySemanticsLabel('Previous'));
        final next = t.getSize(find.bySemanticsLabel('Next'));
        expect(previous.width, greaterThanOrEqualTo(48));
        expect(next.width, greaterThanOrEqualTo(48));
        await h.close(t);
      },
    );
  }
}
