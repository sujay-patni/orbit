import 'package:orbit/features/security/domain/security_policy.dart';

enum LockPhase { initializing, locked, authenticating, unlocked, disabled, error }

class LockSnapshot {
  const LockSnapshot(this.phase, this.policy, this.foreground, this.requestId);
  final LockPhase phase;
  final SecurityPolicy? policy;
  final bool foreground;
  final int? requestId;
  bool get contentAllowed => foreground && (phase == LockPhase.disabled || phase == LockPhase.unlocked);
}

/// Main-isolate reducer. The clock is monotonic and the
/// authenticated state is NEVER serialized.
class LockController {
  LockController(this._elapsedMillis);
  final int Function() _elapsedMillis;

  SecurityPolicy? _policy;
  LockPhase _phase = LockPhase.initializing;
  bool _foreground = false;
  int? _backgroundAt;
  int? _requestId;
  int _generation = 0;
  bool _authSucceeded = false;
  bool _authenticated = false;

  LockSnapshot get snapshot => LockSnapshot(_phase, _policy, _foreground, _requestId);

  void initialize(SecurityPolicy value) {
    if (_policy != null) throw StateError('Policy already initialized');
    _policy = value;
    _phase = value.lockEnabled ? LockPhase.locked : LockPhase.disabled;
  }

  void initializationFailed() {
    _invalidate();
    _phase = LockPhase.error;
  }

  void onForeground({bool deviceLocked = false}) {
    _foreground = true;
    if (_phase == LockPhase.error) return;
    if (deviceLocked) {
      lockNow();
      return;
    }
    final p = _policy;
    if (p == null) return;
    if (_requestId != null) return; // Returning from an owned credential prompt, not a new session.
    final leftAt = _backgroundAt;
    final elapsed = leftAt == null ? null : _elapsedMillis() - leftAt;
    if (p.lockEnabled && _authenticated && elapsed != null && (elapsed < 0 || elapsed >= p.graceMillis)) _invalidate();
    _backgroundAt = null;
    _phase = !p.lockEnabled ? LockPhase.disabled : (_authenticated ? LockPhase.unlocked : LockPhase.locked);
  }

  void onBackground() {
    _foreground = false;
    // System-owned authentication pauses our activity too. Keep the request, not the UI.
    if (_requestId == null && _backgroundAt == null) _backgroundAt = _elapsedMillis();
  }

  void onScreenLocked() => lockNow();

  void lockNow() {
    final failed = _phase == LockPhase.error;
    _invalidate();
    if (failed) return;
    if (_policy != null) _phase = _policy!.lockEnabled ? LockPhase.locked : LockPhase.disabled;
  }

  /// Returns null for duplicates/background attempts. A change can enable lock from Disabled.
  int? beginAuthentication({bool forPolicyChange = false}) {
    if (!_foreground || _policy == null || _requestId != null || _phase == LockPhase.error) return null;
    if (!forPolicyChange && _policy!.lockEnabled != true) return null;
    final id = ++_generation;
    _requestId = id;
    _authSucceeded = false;
    _phase = LockPhase.authenticating;
    return id;
  }

  /// Stage success until foreground and durable policy writes have both been checked by the host.
  bool authenticationSucceeded(int id) {
    if (_requestId != id) return false;
    _authSucceeded = true;
    return true;
  }

  bool finishAuthentication(int id, {SecurityPolicy? newPolicy}) {
    if (_requestId != id || !_authSucceeded || !_foreground) return false;
    if (newPolicy != null) _policy = newPolicy;
    _requestId = null;
    _authSucceeded = false;
    _backgroundAt = null;
    _authenticated = true;
    _phase = _policy?.lockEnabled == true ? LockPhase.unlocked : LockPhase.disabled;
    return true;
  }

  void cancelAuthentication(int id) {
    if (_requestId != id) return;
    _invalidate();
    _phase = _policy?.lockEnabled == true ? LockPhase.locked : LockPhase.disabled;
  }

  /// Called only for a successfully persisted change which did not need fresh authentication.
  void applyPolicy(SecurityPolicy value) {
    if (_requestId != null) throw StateError('Check failed.');
    final current = _policy ?? (throw StateError('Required value was null.'));
    if (value.requiresAuthenticationFrom(current)) throw StateError('Check failed.');
    _policy = value;
    _phase = !value.lockEnabled ? LockPhase.disabled : (_authenticated ? LockPhase.unlocked : LockPhase.locked);
  }

  void _invalidate() {
    _generation++;
    _requestId = null;
    _authSucceeded = false;
    _authenticated = false;
    _backgroundAt = null;
  }
}

/// Window capture rules: FLAG_SECURE and Recents screenshots.
class CapturePolicy {
  const CapturePolicy(this.secureWindow, this.suppressRecents);
  final bool secureWindow, suppressRecents;

  static CapturePolicy resolve(SecurityPolicy? policy, bool privateContentAllowed, int api) {
    if (policy == null || !privateContentAllowed) return const CapturePolicy(true, true);
    return CapturePolicy(!policy.allowScreenshots || (api < 33 && policy.protectRecents), policy.protectRecents);
  }
}

/// When the synchronous window cover may be removed.
abstract final class CoverPolicy {
  static bool reveal({required bool resumed, required bool composedPrivate, required bool privateAllowedNow}) =>
      resumed && !(composedPrivate && !privateAllowedNow);
}
