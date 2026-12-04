import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/core/design_system/display/orbit_list_row.dart';
import 'package:orbit/core/platform/orbit_platform.dart';
import 'package:orbit/core/preferences/key_value_store.dart';
import 'package:orbit/features/security/domain/security_policy.dart';
import 'package:orbit/features/security/presentation/lock_controller.dart';
import 'package:orbit/features/security/presentation/security_host.dart';

import '../../more/more_test_host.dart';

class _Window implements WindowPrivacy {
  _Window(this.sdk);
  final int sdk;
  final captures = <CapturePolicy>[];
  VoidCallback? screenOff;
  @override
  Future<void> setCapture(CapturePolicy value) async => captures.add(value);
  @override
  Future<void> revealCover() async {}
  @override
  Future<bool> deviceLocked() async => false;
  @override
  Future<int> elapsedRealtime() async => 0;
  @override
  Future<int> sdkInt() async => sdk;
  @override
  Future<void> moveTaskToBack() async {}
  @override
  set onScreenOff(VoidCallback value) => screenOff = value;
}

class _Auth implements Authenticator {
  bool answer = true;
  int calls = 0;
  @override
  Future<bool> authenticate() async {
    calls++;
    return answer;
  }
}

class _FailingStore extends MemoryKeyValueStore {
  @override
  Future<void> write(Map<String, Object?> values) async => throw StateError('synthetic failed preference write');
}

void main() {
  late MoreTestHost fixture;
  late _Window window;
  late _Auth auth;
  late SecurityPreferences preferences;
  setUp(() {
    fixture = MoreTestHost();
    window = _Window(35);
    auth = _Auth();
    preferences = SecurityPreferences(MemoryKeyValueStore());
  });
  Future<void> boot(WidgetTester t) => fixture.boot(
    t,
    route: 'privacy',
    securityPreferences: preferences,
    windowPrivacy: window,
    authenticator: auth,
  );
  SecurityHostState host(WidgetTester t) => t.state<SecurityHostState>(find.byType(SecurityHost));
  Future<void> tap(WidgetTester t, String label) async {
    final row = find.widgetWithText(OrbitListRow, label);
    await t.scrollUntilVisible(row, 180, scrollable: find.byType(Scrollable).first);
    await Scrollable.ensureVisible(t.element(row), alignment: 0.5);
    await t.pumpAndSettle();
    await t.tap(row);
    await fixture.settle(t);
  }

  Future<void> changeRelock(WidgetTester tester, String label) async {
    await tap(tester, 'Relock after');
    await tester.tap(find.descendant(of: find.byType(BottomSheet), matching: find.text(label)));
    await fixture.settle(tester);
  }

  testWidgets(
    'Privacy route has no tabs, dispatches device settings, persists hidden amounts and returns to More',
    (t) async {
      final calls = <MethodCall>[];
      final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(OrbitPlatform.channel, (call) async {
        calls.add(call);
        return null;
      });
      addTearDown(
        () => messenger.setMockMethodCallHandler(OrbitPlatform.channel, null),
      );
      await boot(t);
      expect(find.text('Privacy & security'), findsOneWidget);
      expect(find.text('Money'), findsNothing);
      await tap(t, 'Device authentication settings');
      expect(
        calls.map((c) => c.method),
        contains('openDeviceSecuritySettings'),
      );
      await tap(t, 'Hide amounts');
      expect((await t.runAsync(preferences.load))!.hideAmounts, isTrue);
      expect(host(t).snapshot.policy!.hideAmounts, isTrue);
      await t.tap(find.byTooltip('Back'));
      await fixture.settle(t);
      expect(fixture.nav.current, 'more');
      expect(find.byTooltip('Show amounts'), findsOneWidget);
      await fixture.close(t);
    },
  );

  testWidgets(
    'Privacy observes non-auth changes and cancelled relaxations retain policy behind the lock gate',
    (t) async {
      await boot(t);
      await tap(t, 'App lock');
      expect(auth.calls, 1);
      expect(host(t).snapshot.policy!.lockEnabled, isTrue);
      await changeRelock(t, 'Immediately');
      expect(auth.calls, 1);
      expect(find.text('Immediately'), findsOneWidget);
      auth.answer = false;
      await changeRelock(t, '5 minutes');
      expect(auth.calls, 2);
      expect(host(t).snapshot.policy!.graceMillis, 0);
      expect((await t.runAsync(preferences.load))!.graceMillis, 0);
      expect(
        find.text('Not changed: device authentication was not completed.'),
        findsNothing,
      );
      expect(host(t).snapshot.phase, LockPhase.locked);
      expect(find.text('Orbit is locked'), findsOneWidget);
      auth.answer = true;
      await t.tap(find.text('Unlock'));
      await fixture.settle(t);
      expect(auth.calls, 3);
      await changeRelock(t, '1 minute');
      expect(auth.calls, 4);
      expect(find.text('1 minute'), findsOneWidget);
      expect((await t.runAsync(preferences.load))!.graceMillis, 60000);
      await fixture.close(t);
    },
  );

  testWidgets(
    'Lock now uses the host gate, then unlock restores the same Privacy route',
    (t) async {
      await t.runAsync(
        () => preferences.save(SecurityPolicy(lockEnabled: true)),
      );
      await boot(t);
      expect(auth.calls, 1);
      auth.answer = false;
      await tap(t, 'Lock now');
      expect(host(t).snapshot.phase, LockPhase.locked);
      expect(find.text('Orbit is locked'), findsOneWidget);
      expect(find.text('Privacy & security'), findsNothing);
      expect(fixture.nav.current, 'privacy');
      auth.answer = true;
      await t.tap(find.text('Unlock'));
      await fixture.settle(t);
      expect(find.text('Privacy & security'), findsOneWidget);
      expect(fixture.nav.current, 'privacy');
      await fixture.close(t);
    },
  );

  testWidgets(
    'Privacy uses actual host SDK to disable older-Android screenshots while Recents is protected',
    (t) async {
      window = _Window(32);
      await boot(t);
      await tap(t, 'Allow screenshots while unlocked');
      expect(host(t).snapshot.policy!.allowScreenshots, isFalse);
      expect(
        find.text(
          'Protecting Recents also blocks screenshots on this device.',
        ),
        findsOneWidget,
      );
      await tap(t, 'Protect Recents preview');
      await tap(t, 'Allow screenshots while unlocked');
      expect(host(t).snapshot.policy!.allowScreenshots, isTrue);
      expect((await t.runAsync(preferences.load))!.allowScreenshots, isTrue);
      await fixture.close(t);
    },
  );

  testWidgets(
    'failed policy persistence shows the host error and keeps private content gated',
    (t) async {
      preferences = SecurityPreferences(_FailingStore());
      await boot(t);
      await tap(t, 'Hide amounts');
      expect(host(t).snapshot.phase, LockPhase.error);
      expect(
        find.text(
          'Privacy settings could not be saved. Close and reopen Orbit to retry.',
        ),
        findsOneWidget,
      );
      expect(find.text('Privacy & security'), findsNothing);
      expect(host(t).snapshot.policy!.hideAmounts, isFalse);
      await fixture.close(t);
    },
  );
}
