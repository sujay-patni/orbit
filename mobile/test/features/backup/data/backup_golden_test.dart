import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/core/preferences/settings.dart';
import 'package:orbit/features/backup/data/backup.dart';
import 'package:orbit/features/backup/data/backup_crypto.dart';

/// Checks backups from earlier Orbit releases against a reference fixture and
/// writes `test/golden/backup_dart.json` for compatibility checks.
void main() {
  final golden = jsonDecode(
    File('test/golden/backup.json').readAsStringSync(),
  ) as Map<String, dynamic>;
  final cases = (golden['cases'] as List).cast<Map<String, dynamic>>();

  String resave(String json) {
    final d = Backup.fromJson(json);
    return Backup.toJson(
      d,
      d.settings ?? const Settings(),
      modules: Backup.modules(json),
      exportedAt: 0,
    );
  }

  test('fixture covers every kind of case', () {
    expect(cases, hasLength(30));
    expect(
      cases.where((c) => (jsonDecode(c['json'] as String) as Map)['version'] == 4),
      isNotEmpty,
    );
    expect(
      cases.where(
        (c) => !(jsonDecode(c['json'] as String) as Map).containsKey('settings'),
      ),
      isNotEmpty,
    );
  });

  for (final c in cases) {
    test(
      '${c['id']}: older JSON reads and resaves to the expected fields',
      () {
        // Earlier releases saved format 6. Orbit 0.5 and later write format 7.
        final reference = jsonDecode(c['resaved'] as String) as Map<String, dynamic>;
        expect(reference['version'], 6);
        expect(jsonDecode(resave(c['json'] as String)), {...reference, 'version': Backup.version});
      },
    );
  }

  test('every reference .orbk decrypts to its JSON (one at the default 310k iterations)', () async {
    for (final c in cases) {
      final bytes = base64.decode(c['orbk'] as String);
      expect(
        await BackupCrypto.decrypt(bytes, c['passphrase'] as String),
        c['json'],
        reason: c['id'] as String?,
      );
    }
  }, timeout: const Timeout(Duration(minutes: 2)));

  test('writes backups for cross-version compatibility checks', () async {
    final out = <Map<String, dynamic>>[];
    for (final (i, c) in cases.indexed) {
      final json = resave(c['json'] as String);
      final salt = Uint8List.fromList(
        List.generate(16, (k) => (k * 11 + i) & 0xff),
      );
      final key = await BackupCrypto.deriveKey(
        c['passphrase'] as String,
        salt,
        iterations: 1000,
      );
      final iv = Uint8List.fromList(
        List.generate(12, (k) => (k * 5 + i) & 0xff),
      );
      final orbk = await BackupCrypto.encrypt(json, key, salt, 1000, iv: iv);
      out.add({
        'id': c['id'],
        'json': json,
        'orbk': base64.encode(orbk),
        'passphrase': c['passphrase'],
      });
    }
    // Deterministic (fixed salt and IV), so the committed file only changes when the format does.
    File('test/golden/backup_dart.json').writeAsStringSync(jsonEncode({'cases': out}));
  });
}
