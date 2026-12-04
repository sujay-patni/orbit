import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/features/capture/data/parse/capture_parser.dart';

/// Package visibility covers the provider registry and launchable activities, and the manifest declares the
/// listener service. Native behaviour itself is checked on the emulator (TESTS.md), not here.
void main() {
  final manifest = File('android/app/src/main/AndroidManifest.xml').readAsStringSync();

  test('<queries> lists exactly the provider registry packages', () {
    final queries = RegExp(r'<queries>([\s\S]*?)</queries>').firstMatch(manifest)!.group(1)!;
    final listed = {for (final m in RegExp(r'<package android:name="([^"]+)"').allMatches(queries)) m.group(1)!};
    expect(listed, {for (final p in CaptureProviders.all) ...p.packages});
    expect(queries, contains('android.intent.action.MAIN'));
    expect(queries, contains('android.intent.category.LAUNCHER'));
    expect(manifest.contains('QUERY_ALL_PACKAGES'), isFalse);
  });

  test('listener service is bound only by the system', () {
    expect(manifest, contains('.capture.CaptureNotificationListener'));
    expect(manifest, contains('android.permission.BIND_NOTIFICATION_LISTENER_SERVICE'));
    final service = RegExp(r'<service android:name="\.capture\.CaptureNotificationListener"[^>]*>')
        .firstMatch(manifest)!
        .group(0)!;
    expect(service, contains('android:enabled="false"'), reason: 'disabled until the person opts in');
  });

  test('SMS receiver (phase B) is disabled until opted in and accepts only system SMS broadcasts', () {
    expect(manifest, contains('android.permission.RECEIVE_SMS'));
    expect(manifest, contains('android.permission.READ_SMS'));
    final receiver = RegExp(r'<receiver android:name="\.capture\.CaptureSmsReceiver"[^>]*>')
        .firstMatch(manifest)!
        .group(0)!;
    expect(receiver, contains('android:enabled="false"'), reason: 'disabled until the person turns SMS on');
    expect(receiver, contains('android:permission="android.permission.BROADCAST_SMS"'));
  });
}
