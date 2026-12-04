import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/core/platform/orbit_platform.dart';

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  final calls = <MethodCall>[];
  const android = OrbitNotifications.forTesting(android: true);
  Object? reply;
  setUp(() {
    calls.clear();
    reply = null;
    binding.defaultBinaryMessenger.setMockMethodCallHandler(
      OrbitPlatform.channel,
      (call) async {
        calls.add(call);
        return reply;
      },
    );
  });
  tearDown(
    () => binding.defaultBinaryMessenger.setMockMethodCallHandler(
      OrbitPlatform.channel,
      null,
    ),
  );

  test(
    'Android post, cancel and settings use the shared platform channel',
    () async {
      reply = true;
      expect(
        await android.post(
          OrbitNotificationChannel.budgets,
          key: 'near-limit',
          title: 'Budget alert',
          text: 'A budget is close to its limit',
          route: 'goals',
        ),
        isTrue,
      );
      expect(calls.single.method, 'notifyPost');
      expect(calls.single.arguments, {
        'channel': 'BUDGETS',
        'key': 'near-limit',
        'title': 'Budget alert',
        'text': 'A budget is close to its limit',
        'route': 'goals',
      });
      await android.cancel(OrbitNotificationChannel.budgets, 'near-limit');
      expect(calls.last.method, 'notifyCancel');
      expect(calls.last.arguments, {'channel': 'BUDGETS', 'key': 'near-limit'});
      await android.openSettings(OrbitNotificationChannel.capture);
      expect(calls.last.method, 'notifyOpenSettings');
      expect(calls.last.arguments, {'channel': 'CAPTURE'});
      await android.openSettings();
      expect(calls.last.arguments, {'channel': null});
      expect(
        calls.map((c) => c.method),
        isNot(contains('notifyRequestPermission')),
      );
    },
  );

  test(
    'blocked posts return false; permission is requested only explicitly',
    () async {
      reply = false;
      expect(
        await android.post(
          OrbitNotificationChannel.agent,
          key: 'access',
          title: 'Orbit',
          text: 'Agent access',
        ),
        isFalse,
      );
      expect(calls.map((c) => c.method), ['notifyPost']);
      expect(await android.requestPermission(), isFalse);
      reply = true;
      expect(await android.requestPermission(), isTrue);
      expect(calls.map((c) => c.method), [
        'notifyPost',
        'notifyRequestPermission',
        'notifyRequestPermission',
      ]);
    },
  );

  test(
    'Android status preserves every permission and settings refusal',
    () async {
      for (final entry in {
        'ALLOWED': NotificationStatus.allowed,
        'PERMISSION_NEEDED': NotificationStatus.permissionNeeded,
        'APP_BLOCKED': NotificationStatus.appBlocked,
        'CHANNEL_BLOCKED': NotificationStatus.channelBlocked,
        'UNKNOWN': NotificationStatus.unavailable,
      }.entries) {
        reply = entry.key;
        expect(
          await android.status(OrbitNotificationChannel.capture),
          entry.value,
        );
        expect(calls.last.method, 'notifyStatus');
        expect(calls.last.arguments, {'channel': 'CAPTURE'});
      }
    },
  );

  test(
    'Android tap events, peek and acknowledgement share the native protocol',
    () async {
      final changed = Completer<void>();
      final subscription = android.changes.listen((_) => changed.complete());
      addTearDown(subscription.cancel);
      binding.channelBuffers.push(
        OrbitPlatform.channel.name,
        const StandardMethodCodec().encodeMethodCall(
          const MethodCall('notificationTap'),
        ),
        (_) {},
      );
      await changed.future;
      reply = {'id': 'tap-1', 'channel': 'CAPTURE', 'route': 'capture'};
      final tap = await android.peek();
      expect(tap!.id, 'tap-1');
      expect(tap.route, 'capture');
      expect(calls.single.method, 'peekNotificationTap');
      reply = null;
      await android.acknowledge(tap.id);
      expect(calls.last.method, 'ackNotificationTap');
      expect(calls.last.arguments, {'id': 'tap-1'});
    },
  );

  test('invalid notification arguments never reach Android', () async {
    for (final key in ['', 'k' * 101]) {
      await expectLater(
        android.post(
          OrbitNotificationChannel.capture,
          key: key,
          title: 'Orbit',
          text: 'Review payments',
        ),
        throwsArgumentError,
      );
    }
    await expectLater(
      android.post(
        OrbitNotificationChannel.capture,
        key: 'k',
        title: 'Orbit',
        text: '₹100',
      ),
      throwsArgumentError,
    );
    await expectLater(
      android.post(
        OrbitNotificationChannel.capture,
        key: 'k',
        title: 'Orbit',
        text: 'Review',
        route: '/x',
      ),
      throwsArgumentError,
    );
    expect(calls, isEmpty);
  });

  test('text with amounts is refused; plain counts are fine', () {
    for (final ok in [
      '3 payments to review',
      'Budget for Food is close to its limit',
      'Orbit',
      '12 new',
    ]) {
      expect(OrbitNotifications.isSafeText(ok), isTrue, reason: ok);
    }
    for (final bad in [
      '₹500 spent',
      'Rs 500',
      'Rs.500',
      'INR 2',
      r'$5',
      '1,234 left',
      '12.50 over',
      '€3',
    ]) {
      expect(OrbitNotifications.isSafeText(bad), isFalse, reason: bad);
    }
    expect(OrbitNotifications.isSafeText('x' * 201), isFalse);
  });

  test(
    'post refuses unsafe text or route before reaching the platform',
    () async {
      const n = OrbitPlatform.notifications;
      await expectLater(
        n.post(
          OrbitNotificationChannel.budgets,
          key: 'k',
          title: 'Budget',
          text: '₹100 over',
        ),
        throwsArgumentError,
      );
      await expectLater(
        n.post(
          OrbitNotificationChannel.budgets,
          key: 'k',
          title: 'Budget',
          text: 'Over',
          route: 'https://x.test',
        ),
        throwsArgumentError,
      );
      // Not Android: nothing is shown and nothing throws.
      expect(
        await n.post(
          OrbitNotificationChannel.budgets,
          key: 'k',
          title: 'Budget',
          text: 'Over',
          route: 'goals',
        ),
        isFalse,
      );
      expect(
        await n.status(OrbitNotificationChannel.capture),
        NotificationStatus.unavailable,
      );
      expect(await n.requestPermission(), isFalse);
    },
  );

  test('routes are in-app names only', () {
    for (final ok in [
      'goals',
      'budget/b1/2026-11',
      'people?item=x',
      'capture/inbox',
    ]) {
      expect(OrbitNotifications.isRoute(ok), isTrue, reason: ok);
    }
    for (final bad in [
      '',
      '/goals',
      'https://x.test',
      'goals/../x',
      'intent:#x',
      'a b',
    ]) {
      expect(OrbitNotifications.isRoute(bad), isFalse, reason: bad);
    }
  });

  test('a tap from the platform is parsed strictly', () {
    expect(
      NotificationTap.parse({
        'id': 'i',
        'channel': 'BUDGETS',
        'route': 'goals',
      })!.route,
      'goals',
    );
    expect(
      NotificationTap.parse({'id': 'i', 'channel': 'CAPTURE', 'route': ''})!.route,
      isNull,
    );
    expect(
      NotificationTap.parse({'id': 'i', 'channel': 'NOPE', 'route': ''}),
      isNull,
    );
    expect(
      NotificationTap.parse({'id': '', 'channel': 'AGENT', 'route': ''}),
      isNull,
    );
    expect(
      NotificationTap.parse({'id': 'i', 'channel': 'AGENT', 'route': '/x'}),
      isNull,
    );
    expect(NotificationTap.parse(null), isNull);
  });

  test('native channel names stay stable', () {
    expect(
      [for (final c in OrbitNotificationChannel.values) c.native],
      ['CAPTURE', 'BUDGETS', 'AGENT'],
    );
  });
}
