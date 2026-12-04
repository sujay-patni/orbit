import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/features/security/domain/security_policy.dart';
import 'package:orbit/features/security/presentation/lock_controller.dart';

/// Deterministic lock controller tests with simulated authentication.
void main() {
  var now = 1000;
  setUp(() => now = 1000);
  LockController controller([SecurityPolicy? policy]) => LockController(() => now)
    ..initialize(policy ?? SecurityPolicy(lockEnabled: true))
    ..onForeground();
  int unlock(LockController c) {
    final id = c.beginAuthentication()!;
    expect(c.authenticationSucceeded(id), isTrue);
    expect(c.finishAuthentication(id), isTrue);
    return id;
  }

  test('cold start and uninitialized never expose content', () {
    final c = LockController(() => now)..onForeground();
    expect(c.snapshot.contentAllowed, isFalse);
    c.initialize(SecurityPolicy(lockEnabled: true));
    expect(c.snapshot.phase, LockPhase.locked);
    expect(c.snapshot.contentAllowed, isFalse);
  });

  test('disabled still hides while backgrounded', () {
    final c = controller(SecurityPolicy());
    expect(c.snapshot.contentAllowed, isTrue);
    c.onBackground();
    expect(c.snapshot.contentAllowed, isFalse);
    c.onForeground();
    expect(c.snapshot.contentAllowed, isTrue);
  });

  test('grace before and exactly at the deadline', () {
    final c = controller();
    unlock(c);
    c.onBackground();
    now += 29999;
    c.onForeground();
    expect(c.snapshot.contentAllowed, isTrue);
    c.onBackground();
    now += 30000;
    c.onForeground();
    expect(c.snapshot.contentAllowed, isFalse);
    expect(c.snapshot.phase, LockPhase.locked);
  });

  test('duplicate background does not extend grace', () {
    final c = controller();
    unlock(c);
    c.onBackground();
    now += 20000;
    c.onBackground();
    now += 10000;
    c.onForeground();
    expect(c.snapshot.contentAllowed, isFalse);
  });

  test('immediate relock and monotonic clock regression', () {
    final immediate = controller(SecurityPolicy(lockEnabled: true, graceMillis: 0));
    unlock(immediate);
    immediate.onBackground();
    immediate.onForeground();
    expect(immediate.snapshot.contentAllowed, isFalse);
    final c = controller();
    unlock(c);
    c.onBackground();
    now--;
    c.onForeground();
    expect(c.snapshot.contentAllowed, isFalse);
  });

  test('every configured grace boundary', () {
    for (final grace in SecurityPolicy.graceOptions) {
      final c = controller(SecurityPolicy(lockEnabled: true, graceMillis: grace));
      unlock(c);
      c.onBackground();
      now += grace;
      c.onForeground();
      expect(c.snapshot.contentAllowed, isFalse, reason: 'grace=$grace');
    }
  });

  test('screen lock invalidates pending authentication and the unlocked session', () {
    final c = controller();
    final first = unlock(c);
    c.onScreenLocked();
    expect(c.snapshot.contentAllowed, isFalse);
    expect(c.authenticationSucceeded(first), isFalse);
    final pending = c.beginAuthentication()!;
    c.onScreenLocked();
    expect(c.authenticationSucceeded(pending), isFalse);
    c.onForeground();
    expect(c.snapshot.contentAllowed, isFalse);
  });

  test('owned prompt does not recursively relock or duplicate', () {
    final c = controller();
    final id = c.beginAuthentication()!;
    expect(c.beginAuthentication(), isNull);
    c.onBackground();
    now += 60000;
    expect(c.snapshot.contentAllowed, isFalse);
    c.onForeground();
    expect(c.snapshot.requestId, id);
    expect(c.authenticationSucceeded(id), isTrue);
    expect(c.finishAuthentication(id), isTrue);
    expect(c.snapshot.contentAllowed, isTrue);
  });

  test('success while backgrounded cannot expose content', () {
    final c = controller();
    final id = c.beginAuthentication()!;
    c.onBackground();
    expect(c.authenticationSucceeded(id), isTrue);
    expect(c.finishAuthentication(id), isFalse);
    expect(c.snapshot.contentAllowed, isFalse);
    c.onForeground();
    expect(c.finishAuthentication(id), isTrue);
    expect(c.snapshot.contentAllowed, isTrue);
  });

  test('cancel and stale double callback', () {
    final c = controller();
    final old = c.beginAuthentication()!;
    c.cancelAuthentication(old);
    final current = c.beginAuthentication()!;
    expect(c.authenticationSucceeded(old), isFalse);
    expect(c.finishAuthentication(old), isFalse);
    c.cancelAuthentication(old);
    expect(c.snapshot.requestId, current);
    expect(c.authenticationSucceeded(current), isTrue);
    expect(c.finishAuthentication(current), isTrue);
    expect(c.finishAuthentication(current), isFalse);
  });

  test('a new process does not inherit authentication', () {
    final c = controller();
    unlock(c);
    expect(controller(c.snapshot.policy).snapshot.contentAllowed, isFalse);
  });

  test('failure never becomes disabled on resume or screen lock', () {
    final c = controller(SecurityPolicy())..initializationFailed();
    c.onBackground();
    c.onForeground();
    c.lockNow();
    c.onScreenLocked();
    expect(c.snapshot.phase, LockPhase.error);
    expect(c.snapshot.contentAllowed, isFalse);
    expect(c.beginAuthentication(forPolicyChange: true), isNull);
  });

  test('enabling requires a fresh challenge and commit', () {
    final c = controller(SecurityPolicy());
    final id = c.beginAuthentication(forPolicyChange: true)!;
    expect(c.snapshot.contentAllowed, isFalse);
    expect(c.finishAuthentication(id, newPolicy: SecurityPolicy(lockEnabled: true)), isFalse);
    expect(c.authenticationSucceeded(id), isTrue);
    expect(c.finishAuthentication(id, newPolicy: SecurityPolicy(lockEnabled: true)), isTrue);
    expect(c.snapshot.contentAllowed, isTrue);
    expect(c.snapshot.policy!.lockEnabled, isTrue);
  });

  test('unauthenticated policy relaxation is rejected', () {
    final c = controller();
    expect(() => c.applyPolicy(SecurityPolicy(lockEnabled: false)), throwsStateError);
    final old = SecurityPolicy(lockEnabled: true);
    expect(old.copyWith(graceMillis: 60000).requiresAuthenticationFrom(old), isTrue);
    expect(old.copyWith(protectRecents: false).requiresAuthenticationFrom(old), isTrue);
    expect(old.copyWith(allowScreenshots: true).requiresAuthenticationFrom(old), isTrue);
    expect(old.copyWith(hideAmounts: true).requiresAuthenticationFrom(old), isFalse);
    expect(old.copyWith(graceMillis: 0).requiresAuthenticationFrom(old), isFalse);
  });

  test('capture policy: legacy, modern and locked', () {
    for (final api in [26, 29, 30, 32, 33, 35]) {
      expect(CapturePolicy.resolve(null, false, api).secureWindow, isTrue);
      expect(CapturePolicy.resolve(SecurityPolicy(allowScreenshots: true), false, api).secureWindow, isTrue);
      expect(CapturePolicy.resolve(SecurityPolicy(allowScreenshots: true), true, api).secureWindow, api < 33);
      expect(CapturePolicy.resolve(SecurityPolicy(), true, api).suppressRecents, isTrue);
      expect(
        CapturePolicy.resolve(SecurityPolicy(protectRecents: false, allowScreenshots: true), true, api).secureWindow,
        isFalse,
      );
    }
  });

  test('cover reveals on unchanged resume but not over stale private content', () {
    expect(CoverPolicy.reveal(resumed: true, composedPrivate: false, privateAllowedNow: false), isTrue);
    expect(CoverPolicy.reveal(resumed: true, composedPrivate: true, privateAllowedNow: true), isTrue);
    expect(CoverPolicy.reveal(resumed: true, composedPrivate: false, privateAllowedNow: true), isTrue);
    expect(CoverPolicy.reveal(resumed: true, composedPrivate: true, privateAllowedNow: false), isFalse);
    expect(CoverPolicy.reveal(resumed: false, composedPrivate: false, privateAllowedNow: false), isFalse);
  });

  test('invalid grace rejected', () {
    expect(() => SecurityPolicy(graceMillis: -1), throwsArgumentError);
    expect(() => SecurityPolicy(graceMillis: 123), throwsArgumentError);
  });
}
