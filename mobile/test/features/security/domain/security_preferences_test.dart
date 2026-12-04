import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/core/preferences/key_value_store.dart';
import 'package:orbit/features/security/domain/security_policy.dart';

// Covers older security preferences, including an existing empty file.
void main() {
  test('default, then complete round trip', () async {
    final kv = MemoryKeyValueStore();
    expect(await SecurityPreferences(kv).load(), SecurityPolicy());
    final value = SecurityPolicy(
      lockEnabled: true,
      graceMillis: 300000,
      hideAmounts: true,
      protectRecents: false,
      allowScreenshots: true,
    );
    await SecurityPreferences(kv).save(value);
    expect(await SecurityPreferences(kv).load(), value);
  });

  test('partial or wrong-typed preferences never reset the lock', () async {
    final kv = MemoryKeyValueStore({'lockEnabled': true}, true);
    await expectLater(SecurityPreferences(kv).load(), throwsA(isA<SecurityPreferencesError>()));
    await SecurityPreferences(kv).save(SecurityPolicy(lockEnabled: true));
    kv.values['lockEnabled'] = 'bad';
    await expectLater(SecurityPreferences(kv).load(), throwsA(isA<SecurityPreferencesError>()));
  });

  test('unsupported version and invalid relock time are rejected', () async {
    final kv = MemoryKeyValueStore();
    final store = SecurityPreferences(kv);
    await store.save(SecurityPolicy(lockEnabled: true));
    kv.values['version'] = 99;
    await expectLater(store.load(), throwsA(isA<SecurityPreferencesError>()));
    await store.save(SecurityPolicy(lockEnabled: true));
    kv.values['graceMillis'] = -1;
    await expectLater(store.load(), throwsA(isA<SecurityPreferencesError>()));
  });

  test('a file that exists but reads empty is an error, not "lock off"', () async {
    final kv = MemoryKeyValueStore({}, true);
    await expectLater(SecurityPreferences(kv).load(), throwsA(isA<SecurityPreferencesError>()));
  });

  test('values written by earlier Orbit releases read back unchanged', () async {
    // Same keys and types the previous Orbit release writes (Int version, Long graceMillis, Booleans).
    final kv = MemoryKeyValueStore({
      'version': 1,
      'lockEnabled': true,
      'graceMillis': 60000,
      'hideAmounts': false,
      'protectRecents': true,
      'allowScreenshots': false,
    }, true);
    expect(await SecurityPreferences(kv).load(), SecurityPolicy(lockEnabled: true, graceMillis: 60000));
  });

  test('relaxing a setting needs a fresh challenge; tightening does not', () {
    final locked = SecurityPolicy(lockEnabled: true);
    expect(SecurityPolicy().requiresAuthenticationFrom(SecurityPolicy()), isFalse);
    expect(locked.requiresAuthenticationFrom(SecurityPolicy()), isTrue, reason: 'enable');
    expect(SecurityPolicy().requiresAuthenticationFrom(locked), isTrue, reason: 'disable');
    expect(locked.copyWith(graceMillis: 300000).requiresAuthenticationFrom(locked), isTrue, reason: 'longer grace');
    expect(locked.copyWith(graceMillis: 0).requiresAuthenticationFrom(locked), isFalse, reason: 'shorter grace');
    expect(locked.copyWith(protectRecents: false).requiresAuthenticationFrom(locked), isTrue);
    expect(locked.copyWith(allowScreenshots: true).requiresAuthenticationFrom(locked), isTrue);
    expect(locked.copyWith(hideAmounts: true).requiresAuthenticationFrom(locked), isFalse);
    expect(() => SecurityPolicy(graceMillis: 1234), throwsArgumentError);
  });
}
