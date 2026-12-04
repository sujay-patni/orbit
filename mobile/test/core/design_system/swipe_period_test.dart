import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/core/design_system/components.dart';

/// F9 L7: the month swipe follows the finger, settles or springs back, and respects "Remove animations".
void main() {
  const pageKey = ValueKey('page');
  late int prev, next;

  Future<void> pump(
    WidgetTester t, {
    bool still = false,
    bool enabled = true,
  }) async {
    prev = 0;
    next = 0;
    t.view.physicalSize = const Size(360, 640);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    await t.pumpWidget(
      MaterialApp(
        home: MediaQuery(
          data: MediaQueryData(
            size: const Size(360, 640),
            disableAnimations: still,
          ),
          child: SwipePeriod(
            enabled: enabled,
            onPrev: () => prev++,
            onNext: () => next++,
            child: const SizedBox.expand(
              key: pageKey,
              child: ColoredBox(color: Colors.black),
            ),
          ),
        ),
      ),
    );
  }

  double x(WidgetTester t) => t.getTopLeft(find.byKey(pageKey)).dx;

  testWidgets('the page follows the finger while dragging', (t) async {
    await pump(t);
    final g = await t.startGesture(const Offset(180, 300));
    await g.moveBy(const Offset(30, 0));
    await g.moveBy(const Offset(40, 0));
    await t.pump();
    expect(x(t), greaterThan(30));
    expect(x(t), lessThanOrEqualTo(70));
    await g.moveBy(const Offset(-120, 0));
    await t.pump();
    expect(x(t), lessThan(0), reason: 'follows back past the start');
    await g.up();
    await t.pumpAndSettle();
  });

  testWidgets('a short slow drag springs back and keeps the period', (t) async {
    await pump(t);
    final g = await t.startGesture(const Offset(180, 300));
    for (var i = 0; i < 10; i++) {
      await g.moveBy(
        const Offset(10, 0),
        timeStamp: Duration(milliseconds: 100 * i),
      );
    }
    await g.up(timeStamp: const Duration(milliseconds: 2000));
    await t.pump();
    expect(x(t), greaterThan(0));
    await t.pumpAndSettle();
    expect(x(t), 0);
    expect((prev, next), (0, 0));
  });

  testWidgets('past the threshold the period changes and the page settles', (
    t,
  ) async {
    await pump(t);
    await t.timedDrag(
      find.byKey(pageKey),
      const Offset(200, 0),
      const Duration(seconds: 1),
    );
    expect((prev, next), (1, 0));
    await t.pump(const Duration(milliseconds: 16));
    expect(x(t), lessThan(0), reason: 'the new month enters from the left');
    await t.pumpAndSettle();
    expect(x(t), 0);
    await t.timedDrag(
      find.byKey(pageKey),
      const Offset(-200, 0),
      const Duration(seconds: 1),
    );
    await t.pumpAndSettle();
    expect((prev, next), (1, 1));
  });

  testWidgets('a quick fling changes the period after a short drag', (t) async {
    await pump(t);
    await t.fling(find.byKey(pageKey), const Offset(-80, 0), 1500);
    await t.pumpAndSettle();
    expect((prev, next), (0, 1));
    expect(x(t), 0);
  });

  testWidgets(
    'with Remove animations the page never moves; release still changes the period',
    (t) async {
      await pump(t, still: true);
      final g = await t.startGesture(const Offset(180, 300));
      await g.moveBy(const Offset(100, 0));
      await g.moveBy(const Offset(100, 0));
      await t.pump();
      expect(x(t), 0);
      await g.up();
      await t.pump();
      expect((prev, next), (1, 0));
      expect(x(t), 0);
      expect(t.hasRunningAnimations, isFalse);
    },
  );

  testWidgets('disabled swipe ignores drags', (t) async {
    await pump(t, enabled: false);
    await t.timedDrag(
      find.byKey(pageKey),
      const Offset(200, 0),
      const Duration(seconds: 1),
    );
    await t.pumpAndSettle();
    expect((prev, next), (0, 0));
    expect(x(t), 0);
  });
}
