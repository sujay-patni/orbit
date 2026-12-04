import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:orbit/app/orbit_runtime.dart';
import 'package:orbit/core/platform/orbit_platform.dart';
import 'package:orbit/features/agent/data/agent_loopback_listener.dart';
import 'package:orbit/features/agent/data/agent_runtime_mcp_read_endpoint.dart';
import 'package:orbit/shared/ledger/data/ledger_store.dart';

abstract interface class AgentAccessNotice {
  Future<bool> show();
  Future<void> hide();
}

class _PlatformNotice implements AgentAccessNotice {
  static const key = 'agent-access';
  @override
  Future<bool> show() async {
    const notifications = OrbitPlatform.notifications;
    var status = await notifications.status(OrbitNotificationChannel.agent);
    if (status == NotificationStatus.permissionNeeded) {
      await notifications.requestPermission();
      status = await notifications.status(OrbitNotificationChannel.agent);
    }
    if (status != NotificationStatus.allowed) return false;
    return notifications.post(
      OrbitNotificationChannel.agent,
      key: key,
      title: 'Agent access',
      text: 'Local agent access is on. Keep Orbit open.',
      route: 'agents',
    );
  }

  @override
  Future<void> hide() => OrbitPlatform.notifications.cancel(OrbitNotificationChannel.agent, key);
}

/// One lazy service per runtime. No listener until explicit unlocked foreground enable.
class AgentDesktopService extends ChangeNotifier with WidgetsBindingObserver {
  AgentDesktopService(
    this.runtime, {
    AgentAccessNotice? notice,
    int Function()? elapsedMilliseconds,
    this.requestDeadline = const Duration(seconds: 10),
    bool observeLifecycle = true,
  }) : _notice = notice ?? _PlatformNotice(),
       _endpoint = AgentRuntimeMcpReadEndpoint(runtime),
       _clock = elapsedMilliseconds ?? _monotonicClock(),
       _observe = observeLifecycle {
    runtime.startup.addListener(_runtimeChanged);
    runtime.datasetGeneration.addListener(_runtimeChanged);
    if (_observe) {
      WidgetsBinding.instance.addObserver(this);
      final state = WidgetsBinding.instance.lifecycleState;
      _foreground = state == null || state == AppLifecycleState.resumed || state == AppLifecycleState.inactive;
    }
    _generation = runtime.datasetGeneration.value;
  }
  static final _instances = Expando<AgentDesktopService>();
  static AgentDesktopService of(OrbitRuntime r) => _instances[r] ??= AgentDesktopService(r);
  static Future<void> disposeFor(OrbitRuntime r) async {
    final service = _instances[r];
    _instances[r] = null;
    await service?.disposeService();
  }

  static int Function() _monotonicClock() {
    final clock = Stopwatch()..start();
    return () => clock.elapsedMilliseconds;
  }

  /// Turns on the write tools (orbit_preview_entry / orbit_commit) over the app's one ledger store. Until the
  /// app calls this, the endpoint serves the five reads only.
  void attachStore(LedgerStore store) => _endpoint.attachStore(store);

  final OrbitRuntime runtime;
  final AgentAccessNotice _notice;
  final AgentRuntimeMcpReadEndpoint _endpoint;
  final int Function() _clock;
  final bool _observe;
  final Duration requestDeadline;
  AgentLoopbackListener? _listener;
  Timer? _timer;
  Future<bool>? _start;
  Future<void> _cleanup = Future.value();
  Future<void>? _disposal;
  bool _foreground = true, _disposed = false;
  int _epoch = 0, _generation = 0, _lastTime = 0;
  int? _expiresAt;
  String? message;
  bool get enabled => _listener != null;
  bool get busy => _start != null;
  int? get port => _listener?.port;
  int? get expiresInMilliseconds => _expiresAt == null ? null : (_expiresAt! - _now()).clamp(0, 1800000);
  int _now() {
    final value = _clock();
    if (value > _lastTime) _lastTime = value;
    return _lastTime;
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  bool _allowed(int epoch, int generation) =>
      !_disposed &&
      _foreground &&
      epoch == _epoch &&
      runtime.startup.value is StartupReady &&
      runtime.datasetGeneration.value == generation;

  Future<bool> enable({required bool unlocked, Duration duration = const Duration(minutes: 30)}) {
    if (_disposed ||
        runtime.sampleMode ||
        !unlocked ||
        !_foreground ||
        runtime.startup.value is! StartupReady ||
        duration <= Duration.zero ||
        duration > const Duration(minutes: 30)) {
      return Future.value(false);
    }
    if (enabled) return Future.value(true);
    if (_start != null) return _start!;
    final epoch = ++_epoch, generation = runtime.datasetGeneration.value;
    message = null;
    final work = _enable(epoch, generation, duration);
    _start = work;
    _notify();
    return work.whenComplete(() {
      _start = null;
      _notify();
    });
  }

  Future<bool> _enable(int epoch, int generation, Duration duration) async {
    AgentLoopbackListener? local;
    try {
      await _cleanup;
      if (!_allowed(epoch, generation)) return false;
      if (!await _notice.show()) {
        message = 'Allow the agent access notification before enabling access.';
        return false;
      }
      if (!_allowed(epoch, generation)) return false;
      local = await AgentLoopbackListener.bind(
        handle: _endpoint.handle,
        isCurrent: () => _allowed(epoch, generation) && _expiresAt != null && _now() < _expiresAt!,
        deadline: requestDeadline,
      );
      if (!_allowed(epoch, generation)) return false;
      _expiresAt = _now() + duration.inMilliseconds;
      _endpoint.setAccessEnabled(true);
      _listener = local;
      local = null;
      _timer = Timer(duration, () => unawaited(disable(reason: 'Agent access expired.')));
      _notify();
      return true;
    } catch (_) {
      message = 'Agent access could not start. Try again.';
      return false;
    } finally {
      await local?.close();
      if (_listener == null) {
        try {
          await _notice.hide();
        } catch (_) {}
      }
    }
  }

  Future<void> disable({String? reason}) {
    ++_epoch; // invalidate synchronously, before any socket/notification await
    _endpoint.setAccessEnabled(false);
    _timer?.cancel();
    _timer = null;
    _expiresAt = null;
    final listener = _listener;
    _listener = null;
    if (reason != null) message = reason;
    _notify();
    final previous = _cleanup;
    _cleanup = () async {
      await previous;
      await listener?.close();
      try {
        await _notice.hide();
      } catch (_) {}
    }();
    return Future.wait<void>([_cleanup, if (_start != null) _start!.then<void>((_) {})]).then((_) {});
  }

  void checkExpiry() {
    if (_expiresAt != null && _now() >= _expiresAt!) unawaited(disable(reason: 'Agent access expired.'));
  }

  void _runtimeChanged() {
    if (runtime.startup.value is! StartupReady || runtime.datasetGeneration.value != _generation) {
      unawaited(disable(reason: 'Agent access stopped because Orbit data changed.'));
    }
    _generation = runtime.datasetGeneration.value;
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed || state == AppLifecycleState.inactive;
    if (!_foreground) unawaited(disable(reason: 'Agent access stopped while Orbit was in the background.'));
  }

  Future<void> disposeService() {
    dispose();
    return _disposal ?? Future.value();
  }

  @override
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    if (_observe) WidgetsBinding.instance.removeObserver(this);
    runtime.startup.removeListener(_runtimeChanged);
    runtime.datasetGeneration.removeListener(_runtimeChanged);
    _disposal = disable();
    super.dispose();
  }
}
