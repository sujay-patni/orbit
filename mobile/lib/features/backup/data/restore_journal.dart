import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:orbit/core/platform/orbit_platform.dart';

/// Encrypts journal files with a device-bound key. Plain bytes never reach disk.
abstract interface class JournalCipher {
  Future<Uint8List> seal(Uint8List plain);
  Future<Uint8List> open(Uint8List sealed);
}

/// The journal stores version byte 1, a 12-byte IV, and AES-GCM ciphertext with its tag,
/// with the existing Android Keystore key `orbit_restore_journal`, so a journal it left behind still opens.
class KeystoreJournalCipher implements JournalCipher {
  const KeystoreJournalCipher([this.alias = 'orbit_restore_journal']);
  final String alias;

  @override
  Future<Uint8List> seal(Uint8List plain) async {
    final r = await OrbitPlatform.keystoreEncrypt(alias, plain);
    if (r.iv.length != 12) throw StateError('Unexpected Keystore IV length');
    return (BytesBuilder(copy: false)
          ..addByte(1)
          ..add(r.iv)
          ..add(r.data))
        .toBytes();
  }

  @override
  Future<Uint8List> open(Uint8List sealed) {
    if (sealed.length <= 13 || sealed[0] != 1) throw const FormatException('Unsupported restore journal format');
    return OrbitPlatform.keystoreDecrypt(alias, sealed.sublist(1, 13), sealed.sublist(13));
  }
}

/// One journal per restore operation: an encrypted payload written once, plus a
/// tiny phase file. Writes go through a synced temporary file and a rename, so a crash leaves the old
/// or new file, never half. Same folder, names and phases as the previous Orbit release.
class RestoreJournal {
  RestoreJournal(this.dir, this.cipher) {
    dir.createSync(recursive: true);
  }
  final Directory dir;
  final JournalCipher cipher;

  static const staged = 'STAGED', rollingBack = 'ROLLING_BACK', complete = 'COMPLETE';
  static const discarded = 'DISCARDED', rolledBack = 'ROLLED_BACK';

  File _payload(String op) => File('${dir.path}/$op.journal');
  File _phase(String op) => File('${dir.path}/$op.phase');

  Future<void> _atomicWrite(File target, List<int> bytes) async {
    final tmp = File('${dir.path}/${target.uri.pathSegments.last}.tmp');
    final f = await tmp.open(mode: FileMode.write);
    try {
      await f.writeFrom(bytes);
      await f.flush(); // fsync
    } finally {
      await f.close();
    }
    await tmp.rename(target.path);
  }

  /// Writes then reads back and decrypts, so a journal that cannot be recovered is never relied on.
  Future<void> write(String op, Map<String, Object?> payload) async {
    final plain = Uint8List.fromList(utf8.encode(jsonEncode(payload)));
    await _atomicWrite(_payload(op), await cipher.seal(plain));
    final back = await cipher.open(await _payload(op).readAsBytes());
    if (!_equal(back, plain)) throw StateError('The restore journal did not read back correctly.');
  }

  Future<Map<String, dynamic>> read(String op) async =>
      jsonDecode(utf8.decode(await cipher.open(await _payload(op).readAsBytes()))) as Map<String, dynamic>;

  bool hasPayload(String op) => _payload(op).existsSync();
  Future<void> setPhase(String op, String phase) => _atomicWrite(_phase(op), utf8.encode(phase));
  String? phase(String op) => _phase(op).existsSync() ? _phase(op).readAsStringSync() : null;

  List<String> operations() {
    final ops = <String>{};
    for (final e in dir.listSync().whereType<File>()) {
      final name = e.uri.pathSegments.last;
      if (name.endsWith('.journal') || name.endsWith('.phase')) ops.add(name.substring(0, name.lastIndexOf('.')));
    }
    return ops.toList()..sort();
  }

  /// Payload first: a leftover phase file alone always carries a terminal phase.
  void delete(String op) {
    if (_payload(op).existsSync()) _payload(op).deleteSync();
    if (_phase(op).existsSync()) _phase(op).deleteSync();
  }

  void cleanTemporary() {
    for (final f in dir.listSync().whereType<File>()) {
      if (f.path.endsWith('.tmp')) f.deleteSync();
    }
  }

  static bool _equal(List<int> a, List<int> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }
}
