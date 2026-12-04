import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/core/design_system/design_system.dart';

/// F1 PLAN §14: action snackbars time out, except under TalkBack (D19).
void main() {
  late ScaffoldMessengerState messenger;

  Future<void> host(WidgetTester tester, {bool screenReader = false}) async {
    await tester.pumpWidget(
      MaterialApp(
        home: MediaQuery(
          data: MediaQueryData(accessibleNavigation: screenReader),
          child: ScaffoldMessenger(
            child: Builder(
              builder: (c) {
                messenger = ScaffoldMessenger.of(c);
                return const Scaffold(body: SizedBox.expand());
              },
            ),
          ),
        ),
      ),
    );
  }

  testWidgets('dismisses after its duration; the action is not run', (tester) async {
    await host(tester);
    var acted = 0;
    SnackBarClosedReason? reason;
    OrbitSnackBar.showWithAction(
      messenger,
      content: const Text('Saved'),
      actionLabel: 'Undo',
      onAction: () => acted++,
    ).closed.then((r) => reason = r).ignore();
    await tester.pumpAndSettle();
    expect(find.text('Saved'), findsOneWidget);
    expect(find.byIcon(Icons.close), findsNothing, reason: 'no close icon outside TalkBack');

    await tester.pump(OrbitSnackBar.actionDuration - const Duration(milliseconds: 1));
    expect(find.text('Saved'), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 1));
    await tester.pumpAndSettle();
    expect(find.text('Saved'), findsNothing);
    expect(reason, SnackBarClosedReason.timeout);
    expect(acted, 0);
  });

  testWidgets('the action works within the duration', (tester) async {
    await host(tester);
    var acted = 0;
    SnackBarClosedReason? reason;
    OrbitSnackBar.showWithAction(
      messenger,
      content: const Text('Saved'),
      actionLabel: 'Undo',
      onAction: () => acted++,
    ).closed.then((r) => reason = r).ignore();
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 3));
    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();
    expect(acted, 1);
    expect(reason, SnackBarClosedReason.action);
    expect(find.text('Saved'), findsNothing);
  });

  testWidgets('honours a custom duration', (tester) async {
    await host(tester);
    OrbitSnackBar.showWithAction(
      messenger,
      content: const Text('Linked'),
      actionLabel: 'Undo',
      onAction: () {},
      duration: const Duration(seconds: 7),
    );
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 6));
    expect(find.text('Linked'), findsOneWidget);
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
    expect(find.text('Linked'), findsNothing);
  });

  testWidgets('replaceCurrent hides the previous bar', (tester) async {
    await host(tester);
    OrbitSnackBar.showWithAction(messenger, content: const Text('First'), actionLabel: 'Undo', onAction: () {});
    await tester.pumpAndSettle();
    OrbitSnackBar.showWithAction(
      messenger,
      content: const Text('Second'),
      actionLabel: 'Undo',
      onAction: () {},
      replaceCurrent: true,
    );
    await tester.pumpAndSettle();
    expect(find.text('First'), findsNothing);
    expect(find.text('Second'), findsOneWidget);
  });

  testWidgets('under TalkBack it stays until closed, with a close button', (tester) async {
    await host(tester, screenReader: true);
    var acted = 0;
    SnackBarClosedReason? reason;
    OrbitSnackBar.showWithAction(
      messenger,
      content: const Text('Saved'),
      actionLabel: 'Undo',
      onAction: () => acted++,
    ).closed.then((r) => reason = r).ignore();
    await tester.pumpAndSettle();
    await tester.pump(const Duration(minutes: 10));
    await tester.pumpAndSettle();
    expect(find.text('Saved'), findsOneWidget);
    expect(find.text('Undo'), findsOneWidget);

    final close = find.byIcon(Icons.close);
    expect(close, findsOneWidget);
    expect(tester.getSemantics(close).tooltip.isNotEmpty || tester.getSemantics(close).label.isNotEmpty, isTrue);
    await tester.tap(close);
    await tester.pumpAndSettle();
    expect(find.text('Saved'), findsNothing);
    expect(reason, SnackBarClosedReason.dismiss);
    expect(acted, 0);
  });
}
