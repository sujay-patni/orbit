import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'package:orbit/features/capture/domain/capture_model.dart';

/// A message waiting in the native holding area (PLAN 8.2). [queueId] is only for [CaptureBridge.ack].
class QueuedMessage {
  const QueuedMessage(this.queueId, this.message);
  final int queueId;
  final CaptureMessage message;
}

/// What the native side reports for Setup and Health. Never message text.
class CaptureStatus {
  const CaptureStatus({
    this.listenerAccess = false,
    this.smsPermission = false,
    this.lastReceivedAt,
    this.waiting = 0,
    this.dropped = 0,
  });
  final bool listenerAccess, smsPermission;
  final int? lastReceivedAt;
  final int waiting, dropped;
}

/// Method channel `app.orbit/capture` (owner F1, R1 ruling 5). No parsing, amounts or ledger knowledge on
/// the native side; it only stores and hands over.
abstract interface class CaptureBridge {
  Future<CaptureStatus> status();
  Future<void> openAccessSettings();

  /// Package names whose notifications the listener stores; everything else is dropped unstored.
  Future<void> setSources(Set<String> packages);

  /// Which of the known provider [packages] are installed.
  Future<Set<String>> installedSources(Set<String> packages);
  Future<List<QueuedMessage>> drain(int max);

  /// Deletes drained rows, after they are safely in `capture_events`.
  Future<void> ack(List<int> queueIds);

  /// Clears the holding area ("Delete all capture text now").
  Future<void> clearQueue();

  /// Fires when a message lands while Orbit is open.
  Stream<void> get arrivals;

  // ---- phase B: SMS, off by default (PLAN D5 a) ----

  /// Asks Android for RECEIVE_SMS / READ_SMS when not granted yet. Setup re-reads [status] on resume.
  Future<void> requestSmsPermission();

  /// SMS sender codes (for example `HDFCBK`) whose messages the receiver stores. Empty: the receiver component
  /// is disabled and no SMS is read at all.
  Future<void> setSmsSenders(Set<String> codes);

  /// One-off historic scan: inbox SMS received in [from]..[to] (epoch ms, inclusive) from [codes]. Returned
  /// directly, nothing queued or stored. Throws a [PlatformException] when READ_SMS is not granted.
  Future<List<CaptureMessage>> scanSms(int from, int to, Set<String> codes);
}

typedef LaunchableCaptureApp = ({String package, String label});

/// Explicit discovery queries. Results stay in memory and never change the native allowlist.
abstract interface class CaptureDiscoveryBridge {
  Future<List<LaunchableCaptureApp>> launchableApps();
  Future<List<CaptureMessage>> scanSmsAll(int from, int to);
}

/// Android implementation over `app.orbit/capture`.
class AndroidCaptureBridge implements CaptureBridge, CaptureDiscoveryBridge {
  AndroidCaptureBridge({MethodChannel? channel}) : _channel = channel ?? const MethodChannel('app.orbit/capture') {
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'captureArrived') _arrivals.add(null);
    });
  }
  final MethodChannel _channel;
  final _arrivals = StreamController<void>.broadcast();

  @override
  Stream<void> get arrivals => _arrivals.stream;

  @override
  Future<CaptureStatus> status() async {
    final m = (await _channel.invokeMapMethod<String, Object?>('status')) ?? const {};
    return CaptureStatus(
      listenerAccess: m['listenerAccess'] == true,
      smsPermission: m['smsPermission'] == true,
      lastReceivedAt: m['lastReceivedAt'] as int?,
      waiting: (m['waiting'] as int?) ?? 0,
      dropped: (m['dropped'] as int?) ?? 0,
    );
  }

  @override
  Future<void> openAccessSettings() => _channel.invokeMethod<void>('openAccessSettings');

  @override
  Future<void> setSources(Set<String> packages) => _channel.invokeMethod<void>('setSources', packages.toList()..sort());

  @override
  Future<Set<String>> installedSources(Set<String> packages) async => {
    ...?(await _channel.invokeListMethod<String>('installedSources', packages.toList()..sort())),
  };

  @override
  Future<List<QueuedMessage>> drain(int max) async {
    final rows = await _channel.invokeListMethod<Map<Object?, Object?>>('drain', max) ?? const [];
    return [
      for (final r in rows)
        QueuedMessage(
          r['id'] as int,
          CaptureMessage(
            sourceKind: CaptureSourceKind.fromCode(r['kind'] as String),
            sourceApp: r['app'] as String,
            sender: r['sender'] as String?,
            title: r['title'] as String?,
            body: (r['body'] as String?) ?? '',
            receivedAt: r['receivedAt'] as int,
            deliveryKey: (r['deliveryKey'] as String?) ?? '',
          ),
        ),
    ];
  }

  @override
  Future<void> ack(List<int> queueIds) => _channel.invokeMethod<void>('ack', queueIds);

  @override
  Future<void> clearQueue() => _channel.invokeMethod<void>('clearQueue');

  @override
  Future<void> requestSmsPermission() => _channel.invokeMethod<void>('requestSms');

  @override
  Future<void> setSmsSenders(Set<String> codes) => _channel.invokeMethod<void>('setSmsSenders', codes.toList()..sort());

  @override
  Future<List<CaptureMessage>> scanSms(int from, int to, Set<String> codes) =>
      _scanSms('scanSms', {'from': from, 'to': to, 'senders': codes.toList()..sort()});

  @override
  Future<List<CaptureMessage>> scanSmsAll(int from, int to) => _scanSms('scanSmsAll', {'from': from, 'to': to});

  @override
  Future<List<LaunchableCaptureApp>> launchableApps() async {
    final rows = await _channel.invokeListMethod<Map<Object?, Object?>>('launchableApps') ?? const [];
    return [for (final row in rows) (package: row['package'] as String, label: row['label'] as String)];
  }

  Future<List<CaptureMessage>> _scanSms(String method, Map<String, Object?> arguments) async {
    final rows = await _channel.invokeListMethod<Map<Object?, Object?>>(method, arguments) ?? const [];
    return [
      for (final r in rows)
        CaptureMessage(
          sourceKind: CaptureSourceKind.sms,
          sourceApp: 'sms',
          sender: r['sender'] as String?,
          body: (r['body'] as String?) ?? '',
          receivedAt: r['receivedAt'] as int,
          deliveryKey: (r['deliveryKey'] as String?) ?? '',
        ),
    ];
  }
}

/// Other platforms (and host tests without a fake): nothing is ever captured.
class NoCaptureBridge implements CaptureBridge {
  const NoCaptureBridge();
  @override
  Future<CaptureStatus> status() async => const CaptureStatus();
  @override
  Future<void> openAccessSettings() async {}
  @override
  Future<void> setSources(Set<String> packages) async {}
  @override
  Future<Set<String>> installedSources(Set<String> packages) async => const {};
  @override
  Future<List<QueuedMessage>> drain(int max) async => const [];
  @override
  Future<void> ack(List<int> queueIds) async {}
  @override
  Future<void> clearQueue() async {}
  @override
  Stream<void> get arrivals => const Stream.empty();
  @override
  Future<void> requestSmsPermission() async {}
  @override
  Future<void> setSmsSenders(Set<String> codes) async {}
  @override
  Future<List<CaptureMessage>> scanSms(int from, int to, Set<String> codes) async => const [];
}

/// One shared Android bridge for the whole app. Each [AndroidCaptureBridge] installs the channel's handler, so a
/// second instance (for example Capture setup opened over the inbox) would take `captureArrived` away from the
/// first, and the inbox would stop refreshing when a message lands (device wave 39).
CaptureBridge platformCaptureBridge() => defaultTargetPlatform == TargetPlatform.android && !kIsWeb
    ? (_sharedAndroidBridge ??= AndroidCaptureBridge())
    : const NoCaptureBridge();

AndroidCaptureBridge? _sharedAndroidBridge;
