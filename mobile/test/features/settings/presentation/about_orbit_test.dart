import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/core/platform/orbit_platform.dart';

import '../../more/more_test_host.dart';

void main() {
  testWidgets('Settings opens installed version, privacy and open-source notices', (tester) async {
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(OrbitPlatform.channel, (call) async {
      return call.method == 'applicationVersion' ? '0.6.0 (8)' : null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(OrbitPlatform.channel, null));

    tester.view
      ..physicalSize = const Size(800, 1000)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final host = MoreTestHost();
    await host.boot(tester);
    addTearDown(() => host.close(tester));
    final about = find.text('About Orbit');
    await tester.scrollUntilVisible(about, 250, scrollable: find.byType(Scrollable).first);
    await tester.ensureVisible(about);
    await tester.pumpAndSettle();
    await tester.tap(about.hitTestable());
    await tester.pumpAndSettle();
    expect(find.text('0.6.0 (8)'), findsOneWidget);
    expect(find.text('Apache License 2.0'), findsOneWidget);
    expect(find.text('Open-source licences'), findsOneWidget);
    expect(find.text('Help'), findsOneWidget);

    await tester.tap(find.text('Privacy policy'));
    await tester.pumpAndSettle();
    expect(find.text('On your phone'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
