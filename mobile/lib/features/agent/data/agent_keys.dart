import 'dart:convert';
import 'dart:math';

import 'package:cryptography/cryptography.dart';
import 'package:cryptography/helpers.dart';

/// Per-connection 256-bit bearer keys. Only the SHA-256 digest is persisted.
abstract final class AgentKeys {
  static final _random = Random.secure();
  static final _sha = Sha256();
  static final _keyPattern = RegExp(r'^[A-Za-z0-9_-]{43}$');
  static final _hashPattern = RegExp(r'^[0-9a-f]{64}$');

  static String generate() => base64Url.encode(List.generate(32, (_) => _random.nextInt(256))).replaceAll('=', '');

  static bool validKey(String key) {
    if (key.length != 43 || !_keyPattern.hasMatch(key)) return false;
    try {
      final bytes = base64Url.decode('$key=');
      return bytes.length == 32 && base64Url.encode(bytes).replaceAll('=', '') == key;
    } on FormatException {
      return false;
    }
  }

  static Future<String> hash(String key) async {
    if (!validKey(key)) throw const FormatException('Invalid agent key.');
    final digest = await _sha.hash(utf8.encode(key));
    return digest.bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
  }

  static bool validHash(String hash) => hash.length == 64 && _hashPattern.hasMatch(hash);

  /// Both comparison operands are exactly 32 bytes. Uses the existing cryptography helper;
  /// malformed encodings are rejected first. This is not a runtime timing guarantee from Dart.
  static bool sameHash(String actual, String stored) {
    if (!validHash(actual) || !validHash(stored)) return false;
    List<int> bytes(String h) => [for (var i = 0; i < 64; i += 2) int.parse(h.substring(i, i + 2), radix: 16)];
    return constantTimeBytesEquality.equals(bytes(actual), bytes(stored));
  }

  static Future<bool> verify(String key, String stored) async =>
      validKey(key) && validHash(stored) && sameHash(await hash(key), stored);
}
