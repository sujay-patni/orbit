import 'package:orbit/core/preferences/key_value_store.dart';

/// Device-local privacy policy. Never part of portable Settings
/// or a backup.
class SecurityPolicy {
  SecurityPolicy({
    this.lockEnabled = false,
    this.graceMillis = 30000,
    this.hideAmounts = false,
    this.protectRecents = true,
    this.allowScreenshots = false,
  }) {
    if (!graceOptions.contains(graceMillis)) throw ArgumentError('Invalid relock interval');
  }

  static const graceOptions = [0, 30000, 60000, 300000];

  final bool lockEnabled;
  final int graceMillis;
  final bool hideAmounts;
  final bool protectRecents;
  final bool allowScreenshots;

  /// A relaxation needs a fresh system challenge even in an already unlocked session.
  bool requiresAuthenticationFrom(SecurityPolicy old) =>
      (!old.lockEnabled && lockEnabled) ||
      (old.lockEnabled &&
          (!lockEnabled ||
              graceMillis > old.graceMillis ||
              (old.protectRecents && !protectRecents) ||
              (!old.allowScreenshots && allowScreenshots)));

  SecurityPolicy copyWith({
    bool? lockEnabled,
    int? graceMillis,
    bool? hideAmounts,
    bool? protectRecents,
    bool? allowScreenshots,
  }) => SecurityPolicy(
    lockEnabled: lockEnabled ?? this.lockEnabled,
    graceMillis: graceMillis ?? this.graceMillis,
    hideAmounts: hideAmounts ?? this.hideAmounts,
    protectRecents: protectRecents ?? this.protectRecents,
    allowScreenshots: allowScreenshots ?? this.allowScreenshots,
  );

  @override
  bool operator ==(Object other) =>
      other is SecurityPolicy &&
      other.lockEnabled == lockEnabled &&
      other.graceMillis == graceMillis &&
      other.hideAmounts == hideAmounts &&
      other.protectRecents == protectRecents &&
      other.allowScreenshots == allowScreenshots;
  @override
  int get hashCode => Object.hash(lockEnabled, graceMillis, hideAmounts, protectRecents, allowScreenshots);
}

/// The privacy settings file is unreadable, incomplete or from an unknown version. The app treats
/// this as an error (locks and asks), never as "lock disabled".
class SecurityPreferencesError implements Exception {
  SecurityPreferencesError(this.message);
  final String message;
  @override
  String toString() => message;
}

/// `orbit_security`. Same keys, version 1, same strictness.
class SecurityPreferences {
  SecurityPreferences(this._store);
  final KeyValueStore _store;

  static const fileName = 'orbit_security';
  static const _keys = {'version', 'lockEnabled', 'graceMillis', 'hideAmounts', 'protectRecents', 'allowScreenshots'};

  Future<SecurityPolicy> load() async {
    try {
      return await _load();
    } on SecurityPreferencesError {
      rethrow;
    } catch (e) {
      // Wrong-typed values (a type error here, a PlatformException from Android) and invalid values.
      throw SecurityPreferencesError('Privacy settings are invalid: $e');
    }
  }

  Future<SecurityPolicy> _load() async {
    final present = await _store.keysPresent(_keys);
    if (present.isEmpty) {
      if (await _store.fileExists()) throw SecurityPreferencesError('Privacy settings file could not be decoded');
      return SecurityPolicy();
    }
    if (!present.containsAll(_keys) || await _store.getInt('version') != 1) {
      throw SecurityPreferencesError('Privacy settings are incomplete or unsupported');
    }
    return SecurityPolicy(
      lockEnabled: await _store.getBool('lockEnabled') ?? false,
      graceMillis: await _store.getInt('graceMillis') ?? -1,
      hideAmounts: await _store.getBool('hideAmounts') ?? false,
      protectRecents: await _store.getBool('protectRecents') ?? true,
      allowScreenshots: await _store.getBool('allowScreenshots') ?? false,
    );
  }

  Future<void> save(SecurityPolicy p) => _store.write({
    'version': 1,
    'lockEnabled': p.lockEnabled,
    'graceMillis': p.graceMillis,
    'hideAmounts': p.hideAmounts,
    'protectRecents': p.protectRecents,
    'allowScreenshots': p.allowScreenshots,
  });
}
