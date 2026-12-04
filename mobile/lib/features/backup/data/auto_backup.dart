import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/services.dart' show MethodChannel;
import 'package:orbit/core/database/orbit_dao.dart';
import 'package:orbit/core/preferences/key_value_store.dart';
import 'package:orbit/core/preferences/settings.dart';
import 'package:orbit/core/utils/dates.dart';
import 'package:orbit/features/backup/data/backup.dart';
import 'package:orbit/features/backup/data/backup_crypto.dart';
import 'package:orbit/features/backup/data/portable_modules.dart';
import 'package:orbit/features/backup/data/restore_coordinator.dart';
import 'package:orbit/features/backup/data/restore_storage.dart';
import 'package:orbit/shared/ledger/domain/models.dart';
import 'package:uuid/uuid.dart';

/// Wraps the passphrase-derived key with a device-bound key (Android Keystore `orbit_backup_key_wrap`).
abstract interface class BackupKeyWrap {
  Future<({Uint8List iv, Uint8List data})> wrap(Uint8List key);
  Future<Uint8List> unwrap(Uint8List iv, Uint8List wrapped);
}

/// The user's backup folder (Android Storage Access Framework tree URI).
abstract interface class BackupFolder {
  Future<void> take(String tree);
  Future<void> release(String tree);
  Future<String?> name(String tree);

  /// Creates the file, writes it, reads it back and compares; deletes it again on any failure.
  Future<void> write(String tree, String name, Uint8List bytes);

  /// Keeps the newest [keep] files named `<prefix>….orbk`.
  Future<void> rotate(String tree, String prefix, int keep);
}

class KeystoreBackupKeyWrap implements BackupKeyWrap {
  const KeystoreBackupKeyWrap();
  static const _ch = MethodChannel('app.orbit/platform');
  static const alias = 'orbit_backup_key_wrap';
  @override
  Future<({Uint8List iv, Uint8List data})> wrap(Uint8List key) async {
    final r = await _ch.invokeMapMethod<String, Object?>('keystoreEncrypt', {'alias': alias, 'data': key});
    return (iv: r!['iv'] as Uint8List, data: r['data'] as Uint8List);
  }

  @override
  Future<Uint8List> unwrap(Uint8List iv, Uint8List wrapped) async =>
      (await _ch.invokeMethod<Uint8List>('keystoreDecrypt', {'alias': alias, 'iv': iv, 'data': wrapped}))!;
}

class SafBackupFolder implements BackupFolder {
  const SafBackupFolder();
  static const _ch = MethodChannel('app.orbit/platform');
  @override
  Future<void> take(String tree) => _ch.invokeMethod('folderTake', {'tree': tree});
  @override
  Future<void> release(String tree) => _ch.invokeMethod('folderRelease', {'tree': tree});
  @override
  Future<String?> name(String tree) => _ch.invokeMethod<String>('folderName', {'tree': tree});
  @override
  Future<void> write(String tree, String name, Uint8List bytes) =>
      _ch.invokeMethod('folderWrite', {'tree': tree, 'name': name, 'data': bytes});
  @override
  Future<void> rotate(String tree, String prefix, int keep) =>
      _ch.invokeMethod('folderRotate', {'tree': tree, 'prefix': prefix, 'keep': keep});
}

class AutoBackupStatus {
  const AutoBackupStatus({
    this.configured = false,
    this.folderName,
    this.lastSuccessAt,
    this.lastError,
    this.running = false,
    this.bannerHiddenUntil = 0,
  });
  final bool configured;
  final String? folderName;
  final int? lastSuccessAt;
  final String? lastError;
  final bool running;

  /// The reminder banner stays hidden until this day (epoch day) after being dismissed.
  final int bannerHiddenUntil;

  AutoBackupStatus copyWith({bool? running}) => AutoBackupStatus(
    configured: configured,
    folderName: folderName,
    lastSuccessAt: lastSuccessAt,
    lastError: lastError,
    running: running ?? this.running,
    bannerHiddenUntil: bannerHiddenUntil,
  );

  int? daysSinceBackup([int? now]) => lastSuccessAt == null
      ? null
      : LocalDate.fromEpochMs(now ?? DateTime.now().millisecondsSinceEpoch).epochDay -
            LocalDate.fromEpochMs(lastSuccessAt!).epochDay;

  /// Text for the reminder banner on the Trans. tab, or null when all is well (or nothing to back up).
  String? banner(bool hasData, [LocalDate? today]) {
    final day = today ?? LocalDate.today();
    if (!hasData || day.epochDay < bannerHiddenUntil) return null;
    final days = daysSinceBackup(DateTime(day.year, day.month, day.day, 12).millisecondsSinceEpoch);
    if (!configured) return 'Automatic backups are off. Tap to set them up.';
    if (lastError != null) return 'The last backup had a problem. Tap to check.';
    if (days == null) return null;
    if (days >= AutoBackup.staleDays) return 'Last backup $days days ago. Open Orbit daily or tap to back up now.';
    return null;
  }
}

class NeedsPassphrase implements Exception {
  @override
  String toString() => 'This backup is encrypted. Enter its passphrase.';
}

/// Automatic encrypted backups, same settings file (`orbit_backup`), keys,
/// folder (`filesDir/backups`), file names and rotation. Reuses the wrapped key from earlier Orbit releases, so daily
/// backups continue after the update with no passphrase prompt.
class AutoBackup {
  AutoBackup({
    required this.dao,
    required this.prefs,
    required this.localDir,
    required this.settings,
    required this.modules,
    required this.boundary,
    required this.recoveryReady,
    this.unavailableReason,
    this.keyWrap = const KeystoreBackupKeyWrap(),
    this.folder = const SafBackupFolder(),
    int Function()? clock,
  }) : clock = clock ?? (() => DateTime.now().millisecondsSinceEpoch) {
    if (unavailableReason == null) localDir.createSync(recursive: true);
  }

  final OrbitDao dao;
  final KeyValueStore prefs;
  final Directory localDir;
  final Future<Settings> Function() settings;
  final List<RestoreModuleRegistration> modules;
  final RestoreMutationBoundary boundary;
  final bool Function() recoveryReady;
  final String? unavailableReason;
  final BackupKeyWrap keyWrap;
  final BackupFolder folder;
  final int Function() clock;

  void _requireAvailable() {
    if (unavailableReason case final reason?) throw StateError(reason);
  }

  static const keep = 10, keepPreImport = 3, staleDays = 3;
  static const restorePending = 'Orbit is finishing a restore. Try again in a moment.';
  static const folderError =
      "Couldn't write to the backup folder. It may have been moved or deleted. Choose the folder again.";
  static const auto = 'orbit-auto-', preImport = 'orbit-preimport-';
  static const _kBannerHiddenUntil = 'bannerHiddenUntil', _kSalt = 'salt', _kIter = 'iterations';
  static const _kWrapped = 'wrappedKey', _kWrapIv = 'wrapIv', _kFolder = 'folder', _kFolderName = 'folderName';
  static const _kLastOk = 'lastSuccessAt', _kLastError = 'lastError';

  final _statusController = StreamController<AutoBackupStatus>.broadcast();
  AutoBackupStatus _status = const AutoBackupStatus();
  AutoBackupStatus get status => _status;
  Stream<AutoBackupStatus> get statusChanges => _statusController.stream;

  Future<void> _tail = Future.value();
  Future<T> _locked<T>(Future<T> Function() f) {
    final prev = _tail, done = Completer<void>();
    _tail = done.future;
    return prev.then((_) => f()).whenComplete(done.complete);
  }

  Future<AutoBackupStatus> _loadStatus() async {
    final tree = await folderUri();
    final lastOk = await prefs.getInt(_kLastOk) ?? 0;
    return AutoBackupStatus(
      configured: await prefs.getString(_kWrapped) != null,
      folderName: tree == null ? null : (await prefs.getString(_kFolderName) ?? _fallbackName(tree)),
      lastSuccessAt: lastOk > 0 ? lastOk : null,
      lastError: await prefs.getString(_kLastError),
      bannerHiddenUntil: await prefs.getInt(_kBannerHiddenUntil) ?? 0,
    );
  }

  Future<void> refresh({bool running = false}) async {
    _status = (await _loadStatus()).copyWith(running: running);
    _statusController.add(_status);
  }

  /// Records the outcome; a new problem shows the reminder again even if an earlier one was dismissed.
  Future<Map<String, Object?>> _errorEntries(String? error) async => {
    if (error != null && await prefs.getString(_kLastError) == null) _kBannerHiddenUntil: null,
    _kLastError: error,
  };

  /// Hides the reminder for a day when something failed, or a week when backups are just off or old.
  Future<void> hideBanner() async {
    _requireAvailable();
    final days = _status.configured && _status.lastError != null ? 1 : 7;
    await prefs.write({_kBannerHiddenUntil: LocalDate.today().epochDay + days});
    await refresh(running: _status.running);
  }

  // ---- Setup ----

  /// Sets (or changes) the passphrase. New backups use it; existing files keep their own passphrase.
  Future<void> setPassphrase(String passphrase) async {
    _requireAvailable();
    if (passphrase.length < BackupCrypto.minPassphrase) {
      throw ArgumentError('Use at least ${BackupCrypto.minPassphrase} characters.');
    }
    final salt = BackupCrypto.newSalt();
    final key = await BackupCrypto.deriveKey(passphrase, salt);
    final w = await keyWrap.wrap(key);
    await prefs.write({
      _kSalt: base64.encode(salt),
      _kIter: BackupCrypto.defaultIterations,
      _kWrapped: base64.encode(w.data),
      _kWrapIv: base64.encode(w.iv),
    });
    key.fillRange(0, key.length, 0);
    await refresh();
  }

  /// Turns automatic backups off. Files already written stay where they are.
  Future<void> turnOff() async {
    _requireAvailable();
    await prefs.write({_kSalt: null, _kIter: null, _kWrapped: null, _kWrapIv: null, _kLastError: null});
    await refresh();
  }

  /// Remembers the picked folder (null forgets it) and its name for the status.
  Future<void> setFolder(String? tree) async {
    _requireAvailable();
    final old = await folderUri();
    if (old != null && old != tree) {
      try {
        await folder.release(old);
      } catch (_) {}
    }
    if (tree != null) await folder.take(tree);
    await prefs.write({
      _kFolder: tree,
      _kFolderName: tree == null ? null : await folder.name(tree),
      if (await prefs.getString(_kLastError) == folderError) _kLastError: null, // it was about the old folder
    });
    await refresh();
  }

  Future<String?> folderUri() => prefs.getString(_kFolder);

  // ---- Running ----

  /// Backs up when one is set up and none has succeeded today. Safe to call often.
  void runIfDueInBackground() {
    final s = _status;
    if (unavailableReason != null || !s.configured || s.running) return;
    if (s.lastSuccessAt != null && LocalDate.fromEpochMs(s.lastSuccessAt!) == LocalDate.fromEpochMs(clock())) {
      return;
    }
    unawaited(runNow().catchError((_) {}));
  }

  /// Writes, verifies and rotates one encrypted backup now. Throws with a readable message on failure.
  Future<void> runNow() async {
    _requireAvailable();
    // Refused until startup recovery has resolved an interrupted restore; never backs up half of one.
    if (!recoveryReady()) throw StateError(restorePending);
    // Waits for a restore being applied (the boundary), then encrypts/writes without holding it.
    final (data, s, moduleRows) = await boundary.read(
      () async => (
        Backup.portableData(await dao.snapshot()),
        await settings(),
        await PortableModules.backupRows(modules),
      ),
    );
    await _locked(() async {
      final key = await _storedKey();
      if (key == null) throw StateError('Set a backup passphrase first.');
      await refresh(running: true);
      try {
        final json = Backup.toJson(data, s, modules: moduleRows);
        final bytes = await BackupCrypto.encrypt(json, key, (await _salt())!, await _iterations());
        verifyBackupReadBack(await BackupCrypto.decryptWithKey(bytes, key), data, s, moduleRows);
        final name = '$auto${_stamp()}.orbk';
        await _writeLocal(name, bytes);
        _rotateLocal(auto, keep);
        String? folderProblem;
        final tree = await folderUri();
        if (tree != null) {
          try {
            await folder.write(tree, name, bytes);
            await folder.rotate(tree, auto, keep);
          } catch (_) {
            folderProblem = folderError;
          }
        }
        await prefs.write({_kLastOk: clock(), ...await _errorEntries(folderProblem)});
      } catch (e) {
        await prefs.write(await _errorEntries('Backup failed: ${e is StateError ? e.message : e}'));
        rethrow;
      } finally {
        key.fillRange(0, key.length, 0);
        await refresh();
      }
    });
  }

  /// Saves the current data before a restore replaces it; encrypted when a passphrase is set.
  /// The caller (restore storage) already holds the restore boundary.
  Future<File> snapshotBeforeImport() => _locked(() async {
    _requireAvailable();
    final data = Backup.portableData(await dao.snapshot());
    final s = await settings();
    final moduleRows = await PortableModules.backupRows(modules);
    final json = Backup.toJson(data, s, modules: moduleRows);
    final key = await _storedKey();
    // Operation-unique name: two restores in the same second must not share a file.
    final name = '$preImport${_stamp()}-${const Uuid().v4().substring(0, 8)}';
    final File file;
    if (key != null) {
      final bytes = await BackupCrypto.encrypt(json, key, (await _salt())!, await _iterations());
      try {
        verifyBackupReadBack(await BackupCrypto.decryptWithKey(bytes, key), data, s, moduleRows);
      } finally {
        key.fillRange(0, key.length, 0);
      }
      file = await _writeLocal('$name.orbk', bytes);
    } else {
      file = await _writeLocal('$name.json', utf8.encode(json));
      verifyBackupReadBack(await file.readAsString(), data, s, moduleRows);
    }
    _rotateLocal(preImport, keepPreImport);
    return file;
  });

  File? latestPreImport() {
    for (final f in localBackups()) {
      if (f.uri.pathSegments.last.startsWith(preImport)) return f;
    }
    return null;
  }

  /// Backups in Orbit's own folder, newest first (by the stamp after the second '-').
  List<File> localBackups() {
    _requireAvailable();
    String sortKey(File f) {
      final n = f.uri.pathSegments.last;
      final a = n.contains('-') ? n.substring(n.indexOf('-') + 1) : n;
      return a.contains('-') ? a.substring(a.indexOf('-') + 1) : a;
    }

    final files = localDir
        .listSync()
        .whereType<File>()
        .where((f) => f.path.endsWith('.orbk') || f.path.endsWith('.json'))
        .toList();
    files.sort((x, y) => sortKey(y).compareTo(sortKey(x)));
    return files;
  }

  /// Reads a backup file (plain JSON or encrypted). Files made with the current passphrase open without
  /// asking; others need [passphrase], or [NeedsPassphrase] is thrown.
  Future<(OrbitData, Map<String, List<Map<String, dynamic>>>)> readWithModules(
    List<int> bytes, {
    String? passphrase,
  }) async {
    final text = await _readJson(bytes, passphrase);
    return (Backup.fromJson(text), Backup.modules(text));
  }

  Future<PortableBackup> readForRestore(List<int> bytes, {String? passphrase}) async =>
      Backup.forRestore(await _readJson(bytes, passphrase));

  Future<String> _readJson(List<int> bytes, String? passphrase) async {
    _requireAvailable();
    if (!BackupCrypto.isEncrypted(bytes)) return utf8.decode(bytes);
    final h = BackupCrypto.header(bytes);
    final String json;
    final salt = await _salt();
    if (passphrase != null) {
      json = await BackupCrypto.decrypt(bytes, passphrase);
    } else if (salt != null && _equal(salt, h.salt)) {
      final k = (await _storedKey())!;
      try {
        json = await BackupCrypto.decryptWithKey(bytes, k);
      } finally {
        k.fillRange(0, k.length, 0);
      }
    } else {
      throw NeedsPassphrase();
    }
    return json;
  }

  /// The restore storage's "Undo the last import" port.
  RestoreUndoPort undoPort() => _UndoPort(this);

  // ---- Internals ----

  Future<File> _writeLocal(String name, List<int> bytes) async {
    final tmp = File('${localDir.path}/$name.tmp');
    final f = await tmp.open(mode: FileMode.write);
    try {
      await f.writeFrom(bytes);
      await f.flush();
    } finally {
      await f.close();
    }
    return tmp.rename('${localDir.path}/$name');
  }

  void _rotateLocal(String prefix, int keep) {
    final files =
        localDir.listSync().whereType<File>().where((f) => f.uri.pathSegments.last.startsWith(prefix)).toList()
          ..sort((a, b) => b.uri.pathSegments.last.compareTo(a.uri.pathSegments.last));
    for (final f in files.skip(keep)) {
      f.deleteSync();
    }
    for (final f in localDir.listSync().whereType<File>().where((f) => f.path.endsWith('.tmp'))) {
      f.deleteSync();
    }
  }

  String _stamp() {
    final d = DateTime.fromMillisecondsSinceEpoch(clock());
    String two(int v) => v.toString().padLeft(2, '0');
    return '${d.year.toString().padLeft(4, '0')}${two(d.month)}${two(d.day)}-${two(d.hour)}${two(d.minute)}${two(d.second)}';
  }

  static String? _fallbackName(String tree) {
    final last = Uri.parse(tree).pathSegments.lastOrNull;
    if (last == null) return null;
    final a = last.substring(last.lastIndexOf(':') + 1);
    return a.substring(a.lastIndexOf('/') + 1);
  }

  Future<Uint8List?> _salt() async {
    final s = await prefs.getString(_kSalt);
    return s == null ? null : base64.decode(s);
  }

  Future<int> _iterations() async => await prefs.getInt(_kIter) ?? BackupCrypto.defaultIterations;

  /// A private, writable copy: callers wipe it after use, and the platform channel's buffer is read-only.
  Future<Uint8List?> _storedKey() async {
    final wrapped = await prefs.getString(_kWrapped), iv = await prefs.getString(_kWrapIv);
    if (wrapped == null || iv == null) return null;
    return Uint8List.fromList(await keyWrap.unwrap(base64.decode(iv), base64.decode(wrapped)));
  }

  static bool _equal(List<int> a, List<int> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }
}

class _UndoPort implements RestoreUndoPort {
  _UndoPort(this.backups);
  final AutoBackup backups;
  @override
  Future<String> saveBaseline() async => (await backups.snapshotBeforeImport()).uri.pathSegments.last;
  @override
  void delete(String name) {
    final f = File('${backups.localDir.path}/$name');
    if (f.existsSync()) f.deleteSync();
  }
}

/// Full read-back check: every row, module record and portable setting, not only a few counts.
void verifyBackupReadBack(
  String json,
  OrbitData expected,
  Settings settings,
  Map<String, List<Map<String, dynamic>>> modules,
) {
  final back = Backup.fromJson(json);
  final backModules = Backup.modules(json);
  if (jsonEncode(_sortedModules(backModules)) != jsonEncode(_sortedModules(modules))) {
    throw StateError("the backup's feature records didn't read back correctly");
  }
  final a = jsonDecode(Backup.toJson(back, back.settings ?? const Settings(), exportedAt: 0));
  final b = jsonDecode(Backup.toJson(expected, settings, exportedAt: 0));
  if (back.settings == null || jsonEncode(a) != jsonEncode(b)) {
    throw StateError("the backup didn't read back correctly");
  }
}

Object? _sortedModules(Object? v) => switch (v) {
  Map() => {for (final k in (v.keys.cast<String>().toList()..sort())) k: _sortedModules(v[k])},
  List() => [for (final e in v) _sortedModules(e)],
  _ => v,
};
