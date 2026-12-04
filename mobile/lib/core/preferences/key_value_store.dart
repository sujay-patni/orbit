import 'package:orbit/core/platform/orbit_platform.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_android/shared_preferences_android.dart';

/// A small settings file: the existing SharedPreferences files on Android, read and written in place.
abstract class KeyValueStore {
  /// The given keys that are present. Always pass the keys: the Android plugin hides Int-typed
  /// entries (written by the previous Orbit release) from an unfiltered listing.
  Future<Set<String>> keysPresent(Set<String> keys);
  Future<int?> getInt(String key);
  Future<bool?> getBool(String key);
  Future<String?> getString(String key);

  /// Writes every entry (null removes the key).
  Future<void> write(Map<String, Object?> values);

  /// Whether the backing file exists (false when unknown or not file-backed).
  Future<bool> fileExists();
}

/// A named SharedPreferences file (e.g. `orbit_settings`), same file the previous Orbit release used.
class SharedPrefsFile implements KeyValueStore {
  SharedPrefsFile(this.name)
    : _prefs = SharedPreferencesAsync(
        options: SharedPreferencesAsyncAndroidOptions(
          backend: SharedPreferencesAndroidBackendLibrary.SharedPreferences,
          originalSharedPreferencesOptions: AndroidSharedPreferencesStoreOptions(fileName: name),
        ),
      );

  final String name;
  final SharedPreferencesAsync _prefs;

  @override
  Future<Set<String>> keysPresent(Set<String> keys) => _prefs.getKeys(allowList: keys);
  @override
  Future<int?> getInt(String key) => _prefs.getInt(key);
  @override
  Future<bool?> getBool(String key) => _prefs.getBool(key);
  @override
  Future<String?> getString(String key) => _prefs.getString(key);

  @override
  Future<void> write(Map<String, Object?> values) async {
    for (final e in values.entries) {
      final v = e.value;
      switch (v) {
        case null:
          await _prefs.remove(e.key);
        case final bool b:
          await _prefs.setBool(e.key, b);
        case final int i:
          await _prefs.setInt(e.key, i);
        case final String s:
          await _prefs.setString(e.key, s);
        default:
          throw ArgumentError('Unsupported settings value for ${e.key}: ${v.runtimeType}');
      }
    }
  }

  @override
  Future<bool> fileExists() => OrbitPlatform.prefsFileExists(name);
}

/// In-memory store for tests.
class MemoryKeyValueStore implements KeyValueStore {
  MemoryKeyValueStore([Map<String, Object>? initial, this.exists = false]) : values = {...?initial};
  final Map<String, Object> values;
  bool exists;

  @override
  Future<Set<String>> keysPresent(Set<String> keys) async => values.keys.where(keys.contains).toSet();
  @override
  Future<int?> getInt(String key) async => values[key] as int?;
  @override
  Future<bool?> getBool(String key) async => values[key] as bool?;
  @override
  Future<String?> getString(String key) async => values[key] as String?;
  @override
  Future<void> write(Map<String, Object?> v) async {
    for (final e in v.entries) {
      e.value == null ? values.remove(e.key) : values[e.key] = e.value!;
    }
    exists = true;
  }

  @override
  Future<bool> fileExists() async => exists;
}
