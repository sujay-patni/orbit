import 'dart:convert';
import 'dart:io' show gzip;
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orbit/features/backup/data/backup_crypto.dart';

void main() {
  // Low iteration count keeps host tests fast; the format stores it, so behaviour is the same.
  const iterations = 1000;
  final salt = Uint8List.fromList(List.generate(16, (i) => i));
  final iv = Uint8List.fromList(List.generate(12, (i) => 100 + i));

  test('header stores ORBK, version 1, big-endian iterations, salt and IV', () async {
    final key = await BackupCrypto.deriveKey(
      'synthetic pass',
      salt,
      iterations: iterations,
    );
    final bytes = await BackupCrypto.encrypt(
      '{"version":6}',
      key,
      salt,
      iterations,
      iv: iv,
    );
    expect(bytes.sublist(0, 4), ascii.encode('ORBK'));
    expect(bytes[4], 1);
    expect(bytes.sublist(5, 9), [0, 0, 0x03, 0xE8]);
    expect(bytes.sublist(9, 25), salt);
    expect(bytes.sublist(25, 37), iv);
    final h = BackupCrypto.header(bytes);
    expect(h.iterations, iterations);
    expect(h.salt, salt);
  });

  test('round trip with passphrase and with a derived key', () async {
    const json = '{"version":6,"note":"₹ synthetic ✓"}';
    final key = await BackupCrypto.deriveKey(
      'synthetic pass',
      salt,
      iterations: iterations,
    );
    final bytes = await BackupCrypto.encrypt(json, key, salt, iterations);
    expect(await BackupCrypto.decrypt(bytes, 'synthetic pass'), json);
    expect(await BackupCrypto.decryptWithKey(bytes, key), json);
  });

  test(
    'wrong passphrase, edited header or damaged body fail as WrongPassphrase',
    () async {
      final key = await BackupCrypto.deriveKey(
        'synthetic pass',
        salt,
        iterations: iterations,
      );
      final bytes = await BackupCrypto.encrypt('{}', key, salt, iterations);
      await expectLater(
        BackupCrypto.decrypt(bytes, 'other pass'),
        throwsA(isA<WrongPassphrase>()),
      );
      final header = Uint8List.fromList(bytes)..[20] ^= 1; // salt byte: also authenticated as AAD
      await expectLater(
        BackupCrypto.decryptWithKey(header, key),
        throwsA(isA<WrongPassphrase>()),
      );
      final body = Uint8List.fromList(bytes)..[bytes.length - 1] ^= 1;
      await expectLater(
        BackupCrypto.decryptWithKey(body, key),
        throwsA(isA<WrongPassphrase>()),
      );
    },
  );

  test('plain JSON and newer versions are refused before decryption', () async {
    expect(BackupCrypto.isEncrypted(utf8.encode('{"version":6}')), isFalse);
    expect(
      () => BackupCrypto.header(utf8.encode('{"version":6}')),
      throwsFormatException,
    );
    final key = await BackupCrypto.deriveKey(
      'synthetic pass',
      salt,
      iterations: iterations,
    );
    final bytes = Uint8List.fromList(
      await BackupCrypto.encrypt('{}', key, salt, iterations),
    )..[4] = 2;
    expect(() => BackupCrypto.header(bytes), throwsFormatException);
  });

  test(
    'decrypts an independently assembled backup',
    () async {
      // Mirrors BackupCrypto.kt step by step with the reference primitives: PBKDF2WithHmacSHA256,
      // AES/GCM/NoPadding (128-bit tag appended), header as AAD, gzipped UTF-8 JSON.
      const json = '{"version":6,"accounts":[]}';
      final secret = await Pbkdf2(
        macAlgorithm: Hmac.sha256(),
        iterations: iterations,
        bits: 256,
      ).deriveKeyFromPassword(password: 'synthetic pass', nonce: salt);
      final head = Uint8List.fromList([
        ...ascii.encode('ORBK'), 1, 0, 0, 0x03, 0xE8, ...salt, ...iv, //
      ]);
      final box = await AesGcm.with256bits().encrypt(
        gzip.encode(utf8.encode(json)),
        secretKey: secret,
        nonce: iv,
        aad: head,
      );
      final file = [...head, ...box.cipherText, ...box.mac.bytes];
      expect(await BackupCrypto.decrypt(file, 'synthetic pass'), json);
    },
  );

  test('PBKDF2-HMAC-SHA256 matches the RFC 7914 test vector', () async {
    final key = await BackupCrypto.deriveKey(
      'passwd',
      utf8.encode('salt'),
      iterations: 1,
    );
    expect(key.sublist(0, 8), [0x55, 0xac, 0x04, 0x6e, 0x56, 0xe3, 0x08, 0x9f]);
  });
}
