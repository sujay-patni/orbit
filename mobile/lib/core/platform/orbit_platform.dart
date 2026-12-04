import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:orbit/core/platform/orbit_notifications.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

export 'package:orbit/core/platform/orbit_notifications.dart';

/// The few platform facts Dart can't get on its own (Android side: MainActivity.kt).
class OrbitPlatform {
  static const channel = MethodChannel('app.orbit/platform');
  static const _channel = channel;
  static final _events = StreamController<MethodCall>.broadcast(sync: true);
  static bool _listening = false;
  static Stream<MethodCall> get events {
    if (!_listening) {
      _listening = true;
      channel.setMethodCallHandler((call) async {
        _events.add(call);
      });
    }
    return _events.stream;
  }

  /// Orbit's notifications (R0b): post / cancel / status / requestPermission / openSettings, and taps.
  static const notifications = OrbitNotifications();

  static Future<OrbitDocument?> openDocument({List<String> mimeTypes = const ['*/*']}) async {
    final r = await channel.invokeMapMethod<String, Object?>('openDocument', {'mimeTypes': mimeTypes});
    return r == null ? null : OrbitDocument(r['name'] as String, r['data'] as Uint8List);
  }

  static Future<bool> createDocument(
    String name,
    Uint8List data, {
    String mimeType = 'application/octet-stream',
  }) async =>
      await channel.invokeMethod<bool>('createDocument', {'name': name, 'data': data, 'mimeType': mimeType}) ?? false;
  static Future<String?> pickBackupFolder() => channel.invokeMethod<String>('pickBackupFolder');
  static Future<void> openDeviceSecuritySettings() => channel.invokeMethod<void>('openDeviceSecuritySettings');

  /// Path of orbit.db. On Android this is the exact file Room used, so the existing ledger opens in place.
  static Future<String> databasePath([String name = 'orbit.db']) async {
    if (Platform.isAndroid) {
      final path = await _channel.invokeMethod<String>('databasePath', {'name': name});
      if (path != null) return path;
    }
    final dir = await getApplicationSupportDirectory();
    return p.join(dir.path, name);
  }

  static Future<String?> applicationVersion() => _channel.invokeMethod<String>('applicationVersion');

  static Future<String?> applicationId() => _channel.invokeMethod<String>('applicationId');

  static Future<String?> readDatasetMarker() => _channel.invokeMethod<String>('readDatasetMarker');

  static Future<void> writeDatasetMarker(String? value) =>
      _channel.invokeMethod<void>('writeDatasetMarker', {'value': value});

  static Future<void> clearSampleSettings() => _channel.invokeMethod<void>('clearSampleSettings');

  static Future<void> initializeSampleSettings(String grouping, String modules) =>
      _channel.invokeMethod<void>('initializeSampleSettings', {'grouping': grouping, 'modules': modules});

  static Future<void> resumeRealSetup(String progress) =>
      _channel.invokeMethod<void>('resumeRealSetup', {'progress': progress});

  static Future<void> closeForDatasetRestart() => _channel.invokeMethod<void>('closeForDatasetRestart');

  /// Whether the Android settings file `shared_prefs/<name>.xml` exists. Always false elsewhere.
  static Future<bool> prefsFileExists(String name) async {
    if (!Platform.isAndroid) return false;
    return await _channel.invokeMethod<bool>('prefsFileExists', {'name': name}) ?? false;
  }

  /// Android Context.filesDir (holds the restore-journal/ and backups/ folders); app support elsewhere.
  static Future<String> filesDir() async {
    if (Platform.isAndroid) {
      final path = await _channel.invokeMethod<String>('filesDir');
      if (path != null) return path;
    }
    return (await getApplicationSupportDirectory()).path;
  }

  /// AES-256-GCM with an Android Keystore key the previous Orbit release created (aliases `orbit_restore_journal`,
  /// `orbit_backup_key_wrap`). Returns the 12-byte IV and ciphertext + tag.
  static Future<({Uint8List iv, Uint8List data})> keystoreEncrypt(String alias, Uint8List plain) async {
    final r = await _channel.invokeMapMethod<String, Object?>('keystoreEncrypt', {'alias': alias, 'data': plain});
    return (iv: r!['iv'] as Uint8List, data: r['data'] as Uint8List);
  }

  /// Throws [PlatformException] with code `authentication` when the data does not match the key.
  static Future<Uint8List> keystoreDecrypt(String alias, Uint8List iv, Uint8List data) async =>
      (await _channel.invokeMethod<Uint8List>('keystoreDecrypt', {'alias': alias, 'iv': iv, 'data': data}))!;
}

class OrbitDocument {
  const OrbitDocument(this.name, this.bytes);
  final String name;
  final Uint8List bytes;
}
