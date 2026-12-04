import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/core/design_system/motion.dart';

OrbitPageRoute<void> _route(String name, {bool instant = false}) => OrbitPageRoute(
  settings: RouteSettings(name: name),
  instant: instant,
  builder: (_) => Text(name),
);

void main() {
  testWidgets('drill-in pages: 400 ms in, 250 ms out (F9 L5)', (tester) async {
    final r = _route('account/a1');
    expect(r.transitionDuration, const Duration(milliseconds: 400));
    expect(r.reverseTransitionDuration, const Duration(milliseconds: 250));
  });

  testWidgets('the add form slides up: 450 ms in, 250 ms out; editing an entry is a drill-in', (tester) async {
    for (final name in ['edit/new', 'edit/new?type=expense', 'edit/new?preset=b1&type=income']) {
      expect(OrbitMotion.slidesUp(name), isTrue, reason: name);
      expect(_route(name).transitionDuration, const Duration(milliseconds: 450));
      expect(_route(name).reverseTransitionDuration, const Duration(milliseconds: 250));
    }
    for (final name in ['edit/t1', 'edit', 'accountEdit/new', 'memo/new', null]) {
      expect(OrbitMotion.slidesUp(name), isFalse, reason: name);
    }
  });

  testWidgets('tabs and Remove animations make every change instant', (tester) async {
    expect(_route('account/a1', instant: true).transitionDuration, Duration.zero);
    tester.platformDispatcher.accessibilityFeaturesTestValue = const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    expect(OrbitMotion.animationsOff, isTrue);
    expect(_route('account/a1').transitionDuration, Duration.zero);
    expect(_route('edit/new').reverseTransitionDuration, Duration.zero);
  });

  testWidgets('the page under the add form stays still; under a drill-in it shifts left', (tester) async {
    final nav = GlobalKey<NavigatorState>();
    await tester.pumpWidget(MaterialApp(navigatorKey: nav, onGenerateRoute: (s) => _route(s.name!)));
    double left(String text) => tester.getTopLeft(find.text(text, skipOffstage: false)).dx;
    double top(String text) => tester.getTopLeft(find.text(text, skipOffstage: false)).dy;
    final under = top('/');

    nav.currentState!.pushNamed('edit/new');
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    expect(top('edit/new'), greaterThan(under), reason: 'still sliding up');
    expect(left('/'), 0, reason: 'the page underneath does not move');
    await tester.pumpAndSettle();
    expect(top('edit/new'), under);

    nav.currentState!.pop();
    await tester.pumpAndSettle();
    nav.currentState!.pushNamed('account/a1');
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    expect(left('account/a1'), greaterThan(0));
    expect(left('/'), lessThan(0), reason: 'parallax shift under a drill-in');
    await tester.pumpAndSettle();
    expect(left('account/a1'), 0);
  });

  testWidgets('the page under a dialog does not move', (tester) async {
    final nav = GlobalKey<NavigatorState>();
    await tester.pumpWidget(MaterialApp(navigatorKey: nav, onGenerateRoute: (s) => _route(s.name!)));
    final before = tester.getTopLeft(find.text('/'));
    unawaited(
      showDialog<void>(
        context: nav.currentContext!,
        builder: (_) => const AlertDialog(content: Text('dialog')),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(tester.getTopLeft(find.text('/')), before);
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(find.text('/')), before);
    expect(find.text('dialog'), findsOneWidget);
  });
}
