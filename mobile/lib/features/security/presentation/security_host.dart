import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:local_auth/local_auth.dart';
import 'package:orbit/app/orbit_runtime.dart';
import 'package:orbit/core/design_system/page_frame.dart';
import 'package:orbit/core/platform/orbit_platform.dart';
import 'package:orbit/core/theme/theme.dart';
import 'package:orbit/features/security/domain/security_policy.dart';
import 'package:orbit/features/security/presentation/lock_controller.dart';

/// Device authentication: "Unlock Orbit" with biometrics or the screen lock.
abstract interface class Authenticator {
  Future<bool> authenticate();
}

class SystemAuthenticator implements Authenticator {
  final _auth = LocalAuthentication();
  @override
  Future<bool> authenticate() async {
    try {
      return await _auth.authenticate(
        localizedReason: 'Use your device authentication',
        biometricOnly: false,
        persistAcrossBackgrounding: true,
      );
    } on LocalAuthException {
      return false;
    } on PlatformException {
      return false;
    }
  }
}

/// The window/platform side of privacy (Android MainActivity: FLAG_SECURE, Recents, pause cover, clock).
abstract interface class WindowPrivacy {
  Future<void> setCapture(CapturePolicy policy);
  Future<void> revealCover();
  Future<bool> deviceLocked();
  Future<int> elapsedRealtime();
  Future<int> sdkInt();
  Future<void> moveTaskToBack();
  set onScreenOff(VoidCallback callback);
}

class AndroidWindowPrivacy implements WindowPrivacy {
  AndroidWindowPrivacy() {
    OrbitPlatform.events.listen((call) {
      if (call.method == 'screenOff') _screenOff?.call();
    });
  }
  static const _ch = MethodChannel('app.orbit/platform');
  VoidCallback? _screenOff;
  final _clock = Stopwatch()..start();
  bool get _android => Platform.isAndroid;

  @override
  Future<void> setCapture(CapturePolicy p) async {
    if (_android) {
      await _ch.invokeMethod('setCapturePolicy', {'secure': p.secureWindow, 'suppressRecents': p.suppressRecents});
    }
  }

  @override
  Future<void> revealCover() async {
    if (_android) await _ch.invokeMethod('revealCover');
  }

  @override
  Future<bool> deviceLocked() async => _android && (await _ch.invokeMethod<bool>('deviceLocked') ?? false);
  @override
  Future<int> elapsedRealtime() async =>
      _android ? (await _ch.invokeMethod<int>('elapsedRealtime'))! : _clock.elapsedMilliseconds;
  @override
  Future<int> sdkInt() async => _android ? (await _ch.invokeMethod<int>('sdkInt'))! : 35;
  @override
  Future<void> moveTaskToBack() async {
    if (_android) await _ch.invokeMethod('moveTaskToBack');
  }

  @override
  set onScreenOff(VoidCallback callback) => _screenOff = callback;
}

/// Lock gate + restore-recovery gate around the private app.
/// The private tree is built only once content is allowed, then kept mounted (Offstage) while locked so
/// navigation state survives the switch.
class SecurityHost extends StatefulWidget {
  const SecurityHost({
    super.key,
    required this.runtime,
    required this.preferences,
    required this.privacy,
    required this.authenticator,
    required this.builder,
    this.onPrivateAccessChanged,
  });
  final OrbitRuntime runtime;
  final SecurityPreferences preferences;
  final WindowPrivacy privacy;
  final Authenticator authenticator;
  final WidgetBuilder builder;
  final ValueChanged<bool>? onPrivateAccessChanged;

  static SecurityHostState of(BuildContext c) => c.findAncestorStateOfType<SecurityHostState>()!;

  @override
  State<SecurityHost> createState() => SecurityHostState();
}

class SecurityHostState extends State<SecurityHost> with WidgetsBindingObserver {
  int _now = 0;
  late final LockController _lock = LockController(() => _now);
  int _sdk = 35;
  bool _resumed = true;
  bool _everAllowed = false;
  int? _succeededPending;
  final _changes = ValueNotifier(0);
  String? _message;
  bool _committing = false;
  Completer<void>? _policyForeground;

  /// Navigator pages subscribe here instead of depending on an ancestor-State lookup rebuilding.
  Listenable get changes => _changes;
  int get sdkInt => _sdk;
  String? get message => _message;
  bool get busy => _committing;
  bool get contentAllowed => _privateAllowed;

  LockSnapshot get snapshot => _lock.snapshot;
  bool get _recoveryReady => widget.runtime.startup.value is StartupReady;
  bool get _privateAllowed => _lock.snapshot.contentAllowed && _recoveryReady && !_committing;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    widget.runtime.startup.addListener(_changed);
    widget.privacy.onScreenOff = () => _apply(_lock.onScreenLocked);
    unawaited(_init());
  }

  Future<void> _init() async {
    _sdk = await widget.privacy.sdkInt();
    _now = await widget.privacy.elapsedRealtime();
    try {
      _lock.initialize(await widget.preferences.load());
      _message = null;
    } catch (_) {
      _lock.initializationFailed();
      _message = 'Privacy settings could not be read. Retry to continue.';
    }
    _lock.onForeground(deviceLocked: await widget.privacy.deviceLocked());
    _changed();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    widget.runtime.startup.removeListener(_changed);
    final waiting = _policyForeground;
    if (waiting != null && !waiting.isCompleted) waiting.complete();
    _changes.dispose();
    super.dispose();
  }

  @override
  Future<void> didChangeAppLifecycleState(AppLifecycleState state) async {
    if (state == AppLifecycleState.resumed) {
      _resumed = true;
      _now = await widget.privacy.elapsedRealtime();
      final locked = await widget.privacy.deviceLocked();
      _apply(() {
        _lock.onForeground(deviceLocked: locked);
        final id = _succeededPending;
        if (id != null && _lock.finishAuthentication(id)) _succeededPending = null;
      });
    } else if (state == AppLifecycleState.paused || state == AppLifecycleState.hidden) {
      _resumed = false;
      _now = await widget.privacy.elapsedRealtime();
      _apply(_lock.onBackground);
    }
  }

  void _apply(VoidCallback change) {
    change();
    _changed();
  }

  void _changed() {
    if (!mounted) return;
    setState(() {});
    _changes.value++;
    widget.onPrivateAccessChanged?.call(_privateAllowed);
    final s = _lock.snapshot;
    final waiting = _policyForeground;
    if (waiting != null && !waiting.isCompleted && (s.foreground || s.requestId == null)) waiting.complete();
    unawaited(widget.privacy.setCapture(CapturePolicy.resolve(s.policy, _privateAllowed, _sdk)));
    // Auto-prompt once per lock: on becoming locked in the foreground, never right after a cancel.
    final enteredLock =
        s.phase == LockPhase.locked && _lastPhase != LockPhase.locked && _lastPhase != LockPhase.authenticating;
    if (enteredLock) _promptPending = true;
    _lastPhase = s.phase;
    if (_promptPending && s.phase == LockPhase.locked && s.foreground && !_committing) {
      _promptPending = false;
      unawaited(unlock());
    }
  }

  LockPhase? _lastPhase;
  bool _promptPending = false;

  /// Lock now (also used by a future "Lock now" action).
  void lockNow() => _apply(_lock.lockNow);

  Future<void> unlock() async {
    if (_committing) return;
    _message = null;
    final id = _lock.beginAuthentication();
    if (id == null) return;
    _changed();
    final ok = await widget.authenticator.authenticate();
    if (!ok) {
      _apply(() => _lock.cancelAuthentication(id));
      return;
    }
    if (!_lock.authenticationSucceeded(id)) return;
    _apply(() {
      if (!_lock.finishAuthentication(id)) _succeededPending = id;
    });
  }

  /// Saves a privacy change. Relaxations (and enabling the lock) need a fresh device challenge first.
  Future<bool> changePolicy(SecurityPolicy next) async {
    final current = _lock.snapshot.policy;
    if (current == null || !_privateAllowed || _lock.snapshot.requestId != null) return false;
    if (next == current) return true;
    _message = null;
    if (!next.requiresAuthenticationFrom(current)) return _savePolicy(next);
    final id = _lock.beginAuthentication(forPolicyChange: true);
    if (id == null) return false;
    _changed();
    if (!await widget.authenticator.authenticate() || !_lock.authenticationSucceeded(id)) {
      _apply(() => _lock.cancelAuthentication(id));
      return false;
    }
    // A credential result can arrive before the activity's foreground callback. Persist only
    // once foreground; a screen lock or disposal invalidates the outstanding request instead.
    if (!_lock.snapshot.foreground) {
      final waiting = Completer<void>();
      _policyForeground = waiting;
      await waiting.future;
      if (identical(_policyForeground, waiting)) _policyForeground = null;
    }
    if (!mounted || !_lock.snapshot.foreground || _lock.snapshot.requestId != id) return false;
    return _savePolicy(next, requestId: id);
  }

  Future<bool> _savePolicy(SecurityPolicy next, {int? requestId}) async {
    _committing = true;
    _changed();
    try {
      await widget.preferences.save(next);
    } catch (_) {
      if (!mounted) return false;
      _committing = false;
      _lock.initializationFailed();
      _succeededPending = null;
      _message = 'Privacy settings could not be saved. Close and reopen Orbit to retry.';
      _changed();
      return false;
    }
    if (!mounted) return false;
    _committing = false;
    var done = true;
    if (requestId == null) {
      _lock.applyPolicy(next);
    } else {
      done = _lock.finishAuthentication(requestId, newPolicy: next);
      if (!done) {
        _lock.initializationFailed();
        _succeededPending = null;
        _message = 'Reopen Orbit to use the updated privacy settings.';
      }
    }
    _changed();
    return done;
  }

  Future<void> toggleHideAmounts() async {
    final p = _lock.snapshot.policy;
    if (p != null) await changePolicy(p.copyWith(hideAmounts: !p.hideAmounts));
  }

  @override
  Widget build(BuildContext context) {
    final s = _lock.snapshot;
    final allowed = _privateAllowed;
    if (allowed) _everAllowed = true;
    // Reveal the pause cover once the frame for the current state is on screen.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (CoverPolicy.reveal(resumed: _resumed, composedPrivate: allowed, privateAllowedNow: _privateAllowed)) {
        unawaited(widget.privacy.revealCover());
      }
    });
    final private = AmountPrivacy(
      hidden: s.policy?.hideAmounts ?? false,
      enabled: allowed,
      toggle: () => unawaited(toggleHideAmounts()),
      child: Builder(builder: widget.builder),
    );
    // Back while locked is handled per page (PageFrame) and, before the app is built, by OrbitApp.
    return Stack(
      fit: StackFit.expand,
      children: [
        if (_everAllowed)
          Offstage(
            offstage: !allowed,
            child: TickerMode(enabled: allowed, child: private),
          ),
        if (!allowed) _gate(s),
      ],
    );
  }

  Widget _gate(LockSnapshot s) {
    if (_committing) return const _GateScaffold(message: 'Checking privacy settings…', busy: true);
    if (s.contentAllowed) return _RecoveryGate(runtime: widget.runtime);
    final (String message, Widget? action) = switch (s.phase) {
      LockPhase.initializing => ('Checking privacy settings…', null),
      LockPhase.authenticating => ('Complete device authentication to continue.', null),
      LockPhase.error => (
        _message ?? 'Privacy settings are unavailable. Reopen Orbit to retry.',
        s.policy == null ? FilledButton(onPressed: _retryInit, child: const Text('Retry')) : null,
      ),
      LockPhase.locked => (
        'Orbit is locked',
        FilledButton(onPressed: () => unawaited(unlock()), child: const Text('Unlock')),
      ),
      _ => ('Orbit is private while in the background.', null),
    };
    return _GateScaffold(message: message, action: action);
  }

  Future<void> _retryInit() async {
    // A failed read never falls back to defaults; a retry re-reads the file in a fresh controller state.
    try {
      final p = await widget.preferences.load();
      if (_lock.snapshot.policy == null) _lock.initialize(p);
      _message = null;
    } catch (_) {
      _message = 'Privacy settings could not be read. Retry to continue.';
    }
    _changed();
  }
}

class _GateScaffold extends StatelessWidget {
  const _GateScaffold({required this.message, this.action, this.busy = false});
  final String message;
  final Widget? action;
  final bool busy;
  // Intentionally dark in both themes: the lock/loading gate matches Android's `cover` window background
  // so no light frame flashes before unlock. The one allow-listed `Palette` use in features (F9 r5 B3).
  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: Palette.black,
    body: Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text(
              'Orbit',
              style: TextStyle(fontSize: 28, fontWeight: FontWeight.w600, color: Palette.text),
            ),
            const SizedBox(height: 16),
            if (busy) ...[const CircularProgressIndicator(), const SizedBox(height: 16)],
            Text(
              message,
              textAlign: TextAlign.center,
              style: const TextStyle(color: Palette.textDim),
            ),
            if (action != null) ...[const SizedBox(height: 24), action!],
          ],
        ),
      ),
    ),
  );
}

/// "Checking your data…" while an interrupted restore is resolved; the failure message with Try again.
class _RecoveryGate extends StatelessWidget {
  const _RecoveryGate({required this.runtime});
  final OrbitRuntime runtime;
  @override
  Widget build(BuildContext context) => ValueListenableBuilder<StartupState>(
    valueListenable: runtime.startup,
    builder: (context, state, _) => switch (state) {
      StartupRecoveryFailed(:final message) => _GateScaffold(
        message: message,
        action: FilledButton(onPressed: () => unawaited(runtime.retry()), child: const Text('Try again')),
      ),
      _ => const _GateScaffold(message: 'Checking your data…', busy: true),
    },
  );
}
