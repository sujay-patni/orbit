import 'dart:convert';
import 'dart:io' show gzip;
import 'dart:math';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';

/// Encrypted Orbit backup file (.orbk) compatible with earlier Orbit releases.
///
/// Layout: "ORBK" | version (1 byte) | PBKDF2 iterations (4 bytes, big-endian) | salt (16) | IV (12) |
/// ciphertext + 16-byte tag. The header is the AES-GCM associated data. The plaintext is gzipped JSON.
class BackupCrypto {
  static const _magic = [0x4F, 0x52, 0x42, 0x4B]; // "ORBK"
  static const _version = 1;
  static const saltBytes = 16;
  static const _ivBytes = 12;
  static const _tagBytes = 16;
  static const headerBytes = 4 + 1 + 4 + saltBytes + _ivBytes;
  static const defaultIterations = 310000;
  static const minPassphrase = 8;

  static final _aes = AesGcm.with256bits(nonceLength: _ivBytes);

  static Uint8List _random(int n) {
    final r = Random.secure();
    return Uint8List.fromList(List.generate(n, (_) => r.nextInt(256)));
  }

  static Uint8List newSalt() => _random(saltBytes);

  /// PBKDF2-HMAC-SHA256, 256-bit key. Java's PBEKeySpec encodes the passphrase as UTF-8.
  static Future<Uint8List> deriveKey(
    String passphrase,
    List<int> salt, {
    int iterations = defaultIterations,
  }) async {
    final kdf = Pbkdf2(
      macAlgorithm: Hmac.sha256(),
      iterations: iterations,
      bits: 256,
    );
    final key = await kdf.deriveKeyFromPassword(
      password: passphrase,
      nonce: salt,
    );
    return Uint8List.fromList(await key.extractBytes());
  }

  static bool isEncrypted(List<int> bytes) =>
      bytes.length >= headerBytes &&
      bytes[0] == _magic[0] &&
      bytes[1] == _magic[1] &&
      bytes[2] == _magic[2] &&
      bytes[3] == _magic[3];

  static BackupHeader header(List<int> bytes) {
    if (!isEncrypted(bytes)) {
      throw const FormatException("This isn't an encrypted Orbit backup.");
    }
    if (bytes[4] != _version) {
      throw const FormatException(
        'This backup was made by a newer Orbit. Update Orbit to restore it.',
      );
    }
    final iterations = ByteData.sublistView(
      Uint8List.fromList(bytes.sublist(5, 9)),
    ).getInt32(0, Endian.big);
    return BackupHeader(
      iterations,
      Uint8List.fromList(bytes.sublist(9, 9 + saltBytes)),
    );
  }

  static Future<Uint8List> encrypt(
    String json,
    List<int> key,
    List<int> salt,
    int iterations, {
    List<int>? iv,
  }) async {
    if (salt.length != saltBytes) {
      throw ArgumentError('salt must be $saltBytes bytes');
    }
    final nonce = iv ?? _random(_ivBytes);
    final head = BytesBuilder(copy: false)
      ..add(_magic)
      ..addByte(_version)
      ..add(
        (ByteData(4)..setInt32(0, iterations, Endian.big)).buffer.asUint8List(),
      )
      ..add(salt)
      ..add(nonce);
    final headBytes = head.toBytes();
    final box = await _aes.encrypt(
      gzip.encode(utf8.encode(json)),
      secretKey: SecretKey(key),
      nonce: nonce,
      aad: headBytes,
    );
    return (BytesBuilder(copy: false)
          ..add(headBytes)
          ..add(box.cipherText)
          ..add(box.mac.bytes))
        .toBytes();
  }

  /// Decrypts with an already-derived key. Throws [WrongPassphrase] when the key or file is wrong.
  static Future<String> decryptWithKey(List<int> bytes, List<int> key) async {
    header(bytes);
    if (bytes.length < headerBytes + _tagBytes) throw WrongPassphrase();
    final head = bytes.sublist(0, headerBytes);
    final nonce = bytes.sublist(headerBytes - _ivBytes, headerBytes);
    final body = bytes.sublist(headerBytes);
    final box = SecretBox(
      body.sublist(0, body.length - _tagBytes),
      nonce: nonce,
      mac: Mac(body.sublist(body.length - _tagBytes)),
    );
    final List<int> plain;
    try {
      plain = await _aes.decrypt(box, secretKey: SecretKey(key), aad: head);
    } on SecretBoxAuthenticationError {
      throw WrongPassphrase();
    }
    return utf8.decode(gzip.decode(plain));
  }

  static Future<String> decrypt(List<int> bytes, String passphrase) async {
    final h = header(bytes);
    return decryptWithKey(
      bytes,
      await deriveKey(passphrase, h.salt, iterations: h.iterations),
    );
  }
}

class BackupHeader {
  const BackupHeader(this.iterations, this.salt);
  final int iterations;
  final Uint8List salt;
}

class WrongPassphrase implements Exception {
  @override
  String toString() => 'Wrong passphrase, or the backup file is damaged.';
}
